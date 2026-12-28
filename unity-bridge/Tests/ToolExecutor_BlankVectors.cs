using System.Collections.Generic;
using NUnit.Framework;
using UnityEngine;
using GladeAgenticAI.Core.Tools;
using GladeAgenticAI.Services;

namespace GladeAgenticAI.Tests
{
    /// Some AI clients fill in every optional field, so a plain move arrives with
    /// rotation "" and scale "". Those used to be read as 0,0,0: the object shrank to
    /// nothing and the tool reported success. A blank now means "not given".
    public class ToolExecutor_BlankVectors
    {
        private const string Name = "BlankVectorTarget";
        private GameObject _target;

        [SetUp]
        public void CreateTarget()
        {
            _target = new GameObject(Name);
            _target.transform.localScale = new Vector3(2, 2, 2);
            _target.transform.rotation = Quaternion.Euler(0, 45, 0);
        }

        [TearDown]
        public void DestroyTarget()
        {
            Object.DestroyImmediate(_target);
        }

        private static string Run(string tool, string fields)
        {
            return ToolExecutor.ExecuteTool(tool, "{\"gameObjectPath\":\"" + Name + "\"," + fields + "}");
        }

        private static void AssertClose(Vector3 expected, Vector3 actual)
        {
            Assert.Less(Vector3.Distance(expected, actual), 0.001f, $"expected {expected}, got {actual}");
        }

        [TestCase("set_transform")]
        [TestCase("set_local_transform")]
        public void BlankRotationAndScale_AreLeftUnchanged(string tool)
        {
            string result = Run(tool, "\"position\":\"0,5,0\",\"rotation\":\"\",\"scale\":\" \",\"operation\":\"set\"");
            StringAssert.Contains("\"success\":true", result);
            AssertClose(new Vector3(0, 5, 0), _target.transform.position);
            AssertClose(new Vector3(0, 45, 0), _target.transform.eulerAngles);
            AssertClose(new Vector3(2, 2, 2), _target.transform.localScale);
        }

        [Test]
        public void AllBlank_IsAnError()
        {
            string result = Run("set_transform", "\"position\":\"\",\"rotation\":\"\",\"scale\":\"\"");
            StringAssert.Contains("at least one of position, rotation, or scale", result);
            AssertClose(new Vector3(2, 2, 2), _target.transform.localScale);
        }

        [Test]
        public void PartlyBlankVectors_AreRefusedTogether()
        {
            string result = Run("set_transform", "\"position\":\",3,\",\"scale\":\"1,,1\"");
            StringAssert.Contains("\"success\":false", result);
            StringAssert.Contains("position ',3,'", result);
            StringAssert.Contains("scale '1,,1'", result);
            AssertClose(Vector3.zero, _target.transform.position);
            AssertClose(new Vector3(2, 2, 2), _target.transform.localScale);
        }

        [Test]
        public void Batch_IgnoresBlanks_AndReportsFailedEntries()
        {
            string result = ToolExecutor.ExecuteTool("set_transform_batch",
                "{\"transforms\":[" +
                "{\"gameObjectPath\":\"" + Name + "\",\"position\":\"1,0,0\",\"scale\":\"\"}," +
                "{\"gameObjectPath\":\"" + Name + "\",\"position\":\",3,\"}]}");
            StringAssert.Contains("Updated 1 object(s) (1 failed)", result);
            StringAssert.Contains("position ',3,'", result);
            AssertClose(new Vector3(1, 0, 0), _target.transform.position);
            AssertClose(new Vector3(2, 2, 2), _target.transform.localScale);
        }

        [Test]
        public void Batch_WhereNothingApplied_IsAnError()
        {
            string result = ToolExecutor.ExecuteTool("set_transform_batch",
                "{\"transforms\":[{\"gameObjectPath\":\"NoSuchObject\",\"position\":\"1,0,0\"}]}");
            StringAssert.Contains("\"success\":false", result);
            StringAssert.Contains("NoSuchObject", result);
        }

        [Test]
        public void BlankColor_KeepsTheCurrentColor()
        {
            var light = _target.AddComponent<Light>();
            light.color = Color.red;
            string result = Run("set_light_properties", "\"color\":\"\",\"intensity\":3");
            StringAssert.Contains("\"success\":true", result);
            Assert.AreEqual(Color.red, light.color);
            Assert.AreEqual(3f, light.intensity, 0.001f);
        }

        [Test]
        public void CleanVectorArgs_KeepsNumbersColorsAndOtherBlanks()
        {
            var args = new Dictionary<string, object>
            {
                { "size", 1.5f }, { "color", "red" }, { "position", " 1, 2, 3 " }, { "center", null }, { "newString", "" }
            };
            Assert.IsNull(ToolUtils.CleanVectorArgs(args));
            CollectionAssert.AreEquivalent(new[] { "size", "color", "position", "newString" }, args.Keys);
        }
    }
}
