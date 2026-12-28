// Runs inside the VM: switches to the widest 2x mode so window shots are sharp. The mode ends with this process.
import CoreGraphics
import Foundation
let d = CGMainDisplayID()
let o = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
let modes = (CGDisplayCopyAllDisplayModes(d, o) as! [CGDisplayMode]).filter { $0.pixelWidth == 2 * $0.width }
guard let m = modes.max(by: { $0.width < $1.width }) else { print("no 2x mode; shots will be 1x"); exit(1) }
print("\(m.width)x\(m.height) at 2x, error", CGDisplaySetDisplayMode(d, m, nil).rawValue)
sleep(7200)
