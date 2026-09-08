import Foundation
import Testing

import MosaicCore

@Suite
struct InstallLocationTests {
  @Test
  func aWritableApplicationsInstallDoesNotNeedMoving() {
    let location = InstallLocation(
      bundlePath: "/Applications/Mosaic.app",
      volumeIsReadOnly: false
    )
    #expect(location.isTranslocated == false)
    #expect(location.needsMoveToApplications == false)
  }

  @Test
  func aReadOnlyDiskImageNeedsMoving() {
    let location = InstallLocation(
      bundlePath: "/Volumes/Mosaic 1.0.1/Mosaic.app",
      volumeIsReadOnly: true
    )
    #expect(location.needsMoveToApplications)
  }

  @Test
  func appTranslocationNeedsMovingEvenOnAWritableVolume() {
    let location = InstallLocation(
      bundlePath:
        "/private/var/folders/xx/yyy/AppTranslocation/ABC/d/Mosaic.app",
      volumeIsReadOnly: false
    )
    #expect(location.isTranslocated)
    #expect(location.needsMoveToApplications)
  }
}
