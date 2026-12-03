// Unit and render tests of the HUD's rules, run by scripts/hud-unit: the plain functions of
// hud/ActingRules.swift, hud/BorderGlow.swift, hud/PopupFrame.swift and hud/CodePreviewRules.swift (the
// U tests), and the acting label drawn off screen (the V tests). No screen and no permission are
// needed. Exit status: 0 when every test passed, 1 otherwise.
import Foundation

let report = TestReport(script: "hud-unit")
actingTimingTests(report)
trailingSlotTests(report)
borderGlowTests(report)
actingRuleTests(report)
activityRuleTests(report)
borderGlowFormTests(report)
borderGlowRetinaTests(report)
borderGlowWidthTests(report)
actingLabelRenderTests(report)
codeLinkTests(report)
codeEntryTests(report)
codePreviewHoverTests(report)
codePreviewRowTests(report)
codePreviewSizeTests(report)
codePreviewFrameTests(report)
codePreviewRestTests(report)
codeLinkBoxTests(report)
exit(report.finish())
