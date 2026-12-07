import XCTest

final class AppGroupTests: XCTestCase {
    func testProvisioningProfileParsesGroupsInsideCMSContainer() throws {
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Name</key><string>AltStore com.x.zvonok.ABCDE12345</string>
            <key>TeamIdentifier</key><array><string>ABCDE12345</string></array>
            <key>Entitlements</key>
            <dict>
                <key>com.apple.security.application-groups</key>
                <array><string>group.com.x.zvonok.ABCDE12345</string></array>
            </dict>
        </dict>
        </plist>
        """
        // Imitating a CMS wrapper: junk bytes before and after the plist.
        var data = Data([0x30, 0x82, 0x0B, 0x1F, 0x06, 0x09, 0x2A, 0x86])
        data.append(Data(plist.utf8))
        data.append(Data([0xA0, 0x82, 0x07, 0x00, 0xFF]))

        let profile = try XCTUnwrap(ProvisioningProfile(data: data))
        XCTAssertEqual(profile.applicationGroups, ["group.com.x.zvonok.ABCDE12345"])
        XCTAssertEqual(profile.teamIdentifier, "ABCDE12345")
        XCTAssertEqual(profile.name, "AltStore com.x.zvonok.ABCDE12345")
    }

    func testProvisioningProfileRejectsGarbage() {
        XCTAssertNil(ProvisioningProfile(data: Data([0x00, 0x01, 0x02])))
    }

    func testExtensionBundleIDDropsLastComponentKeepingTeamSuffix() {
        XCTAssertEqual(
            AppGroup.appBundleIdentifier(from: "com.x.zvonok.ABCDE12345.widgets", isExtension: true),
            "com.x.zvonok.ABCDE12345"
        )
        XCTAssertEqual(
            AppGroup.appBundleIdentifier(from: "com.x.zvonok.ABCDE12345", isExtension: false),
            "com.x.zvonok.ABCDE12345"
        )
    }
}
