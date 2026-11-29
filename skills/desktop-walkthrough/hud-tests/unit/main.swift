// Unit and render tests of the acting UI, run by scripts/hud-unit: the plain functions of
// hud/ActingRules.swift and hud/BorderGlow.swift (U1 to U22), and the acting label drawn off screen
// (V1 to V7). No screen and no permission are needed. Exit status: 0 when every test passed, 1 otherwise.
import Foundation

let report = TestReport(script: "hud-unit")
actingTimingTests(report)
trailingSlotTests(report)
borderGlowTests(report)
actingRuleTests(report)
borderGlowFormTests(report)
actingLabelRenderTests(report)
exit(report.finish())
