// Unit and render tests of the acting UI, run by scripts/hud-unit: the plain functions of
// hud/ActingRules.swift and hud/BorderGlow.swift (the U tests), and the state ring and its words drawn
// off screen (the V tests). No screen and no permission are needed. Exit status: 0 when every test passed, 1 otherwise.
import Foundation

let report = TestReport(script: "hud-unit")
ringTimingTests(report)
barEndTests(report)
borderGlowTests(report)
actingRuleTests(report)
borderGlowFormTests(report)
borderGlowRetinaTests(report)
borderGlowWidthTests(report)
stateRingRenderTests(report)
ringWordsRenderTests(report)
exit(report.finish())
