import Testing
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import RefractCore
@testable import RefractBridge

@Suite("RefractCore & RefractBridge")
struct RefractCoreTests {

    @Test("Stratified 20-copy recipe generator produces distinct copies with no default mirror")
    func testRecipeGeneratorProduces20DistinctStratifiedCopiesWithNoDefaultMirror() throws {
        let probe = MediaProbe(
            url: URL(fileURLWithPath: "/tmp/sample.mp4"),
            mediaKind: .video,
            width: 1080,
            height: 1920,
            durationSeconds: 15.0,
            frameRate: 30.0,
            bitrate: 8_000_000,
            hasAudio: true
        )

        let recipes = try RecipeGenerator.generateRecipes(
            probe: probe,
            preset: .balanced,
            overrides: .default,
            count: 20,
            baseSeed: 42
        )

        #expect(recipes.count == 20)
        #expect(Set(recipes.map(\.seed)).count == 20)
        #expect(recipes.allSatisfy { !$0.flipHorizontal })

        for r in recipes {
            let margin = RecipeGenerator.inscribedRotationMargin(
                width: probe.evenTargetWidth,
                height: probe.evenTargetHeight,
                degrees: r.rotationDegrees
            )
            #expect(r.cropLeftFraction >= margin.horizontal - 0.0001)
            #expect(r.cropRightFraction >= margin.horizontal - 0.0001)
            #expect(r.cropTopFraction >= margin.vertical - 0.0001)
            #expect(r.cropBottomFraction >= margin.vertical - 0.0001)
        }

        #expect(recipes.filter { $0.speedFactor > 1.0 }.count > 5)
        #expect(recipes.filter { $0.speedFactor < 1.0 }.count > 5)
    }

    @Test("Short silent clip disables trim and audio filters")
    func testShortClipDisablesTrim() throws {
        let shortProbe = MediaProbe(
            url: URL(fileURLWithPath: "/tmp/short.mp4"),
            mediaKind: .video,
            width: 720,
            height: 1280,
            durationSeconds: 1.8,
            frameRate: 30.0,
            hasAudio: false
        )
        let recipes = try RecipeGenerator.generateRecipes(probe: shortProbe, preset: .strong, count: 3, baseSeed: 7)
        for r in recipes {
            #expect(r.trimStartSeconds == 0)
            #expect(r.trimEndSeconds == 0)
            #expect(!r.audioEnabled)
        }
    }

    @Test("Invalid copy count throws RefractError")
    func testInvalidCopyCountThrows() {
        let probe = MediaProbe(url: URL(fileURLWithPath: "/tmp/a.mp4"), mediaKind: .video, width: 1080, height: 1920)
        #expect(throws: Error.self) {
            _ = try RecipeGenerator.generateRecipes(probe: probe, preset: .soft, count: 0)
        }
        #expect(throws: Error.self) {
            _ = try RecipeGenerator.generateRecipes(probe: probe, preset: .soft, count: 21)
        }
    }

    @Test("Image pipeline strips EXIF, generates distinct copies, and preserves visual fidelity")
    func testImageUniquificationStripsEXIFAndPreservesVisualQuality() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("refract-img-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let inputURL = tempDir.appendingPathComponent("photo_with_exif.jpg")
        try createRichTestJPEGWithEXIF(at: inputURL, width: 640, height: 800)

        let outDir = tempDir.appendingPathComponent("out", isDirectory: true)
        let (probe, results) = try await RefractEngine.shared.processFile(
            inputURL: inputURL,
            outputDirectory: outDir,
            preset: .balanced,
            overrides: TransformOverrides(metadataMode: .clean),
            copies: 3,
            baseSeed: 12345
        )

        #expect(probe.mediaKind == .image)
        #expect(results.count == 3)

        var seenHashes = Set<String>()
        for res in results {
            #expect(FileManager.default.fileExists(atPath: res.outputURL.path))
            #expect(res.verification.isBinaryUnique)
            #expect(res.verification.originalSHA256 != res.verification.outputSHA256)
            seenHashes.insert(res.verification.outputSHA256)

            #expect(res.verification.visualSimilaritySSIM > 0.85)
            #expect(res.verification.perceptualShiftPercent > 0.0)

            let outProbe = try MediaProber.probeImage(url: res.outputURL, fileSize: res.outputFileSizeBytes)
            #expect(outProbe.metadataTags["{TIFF}.Software"] == nil)
            #expect(outProbe.metadataTags["{Exif}.UserComment"] == nil)
        }
        #expect(seenHashes.count == 3)
    }

    @Test("Video pipeline handles standard 9:16 with audio, short silent clips, and 10-bit HLG HDR")
    func testVideoPipelineStandardNoAudioAndHDR() async throws {
        let caps = try await BinaryLocator.shared.resolveCapabilities()
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("refract-vid-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // 1. Standard vertical 720x1280 Reel with audio & metadata tags
        let stdVideo = tempDir.appendingPathComponent("reel_test.mp4")
        let genStd = try await ProcessRunner.runCapture(
            executable: caps.ffmpegURL,
            arguments: [
                "-y", "-hide_banner", "-loglevel", "error",
                "-f", "lavfi", "-i", "testsrc2=size=720x1280:rate=30:duration=4",
                "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000:duration=4",
                "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac",
                "-metadata", "comment=secret-editor-tag",
                "-metadata", "artist=original-creator",
                stdVideo.path
            ]
        )
        #expect(genStd.exitCode == 0)

        let outDir = tempDir.appendingPathComponent("out_std", isDirectory: true)
        let (probe, results) = try await RefractEngine.shared.processFile(
            inputURL: stdVideo,
            outputDirectory: outDir,
            preset: .balanced,
            overrides: TransformOverrides(metadataMode: .iphoneDevice),
            copies: 3,
            baseSeed: 999
        )

        #expect(probe.mediaKind == .video)
        #expect(probe.hasAudio)
        #expect(results.count == 3)

        var outputHashes = Set<String>()
        for res in results {
            #expect(res.verification.isBinaryUnique)
            outputHashes.insert(res.verification.outputSHA256)
            #expect(res.verification.visualSimilaritySSIM > 0.78)
            #expect(res.verification.perceptualShiftPercent > 0.0)

            let outProbe = try await MediaProber.probe(url: res.outputURL, capabilities: caps)
            #expect(outProbe.evenTargetWidth == 720)
            #expect(outProbe.evenTargetHeight == 1280)
            #expect(outProbe.hasAudio)
            #expect(outProbe.metadataTags["format.comment"] == nil)
            #expect(outProbe.metadataTags["format.artist"] == nil)
        }
        #expect(outputHashes.count == 3)

        // 2. Short clip without audio (< 2s)
        let silentShort = tempDir.appendingPathComponent("silent_short.mp4")
        let genSilent = try await ProcessRunner.runCapture(
            executable: caps.ffmpegURL,
            arguments: [
                "-y", "-hide_banner", "-loglevel", "error",
                "-f", "lavfi", "-i", "testsrc2=size=640x640:rate=30:duration=1.5",
                "-c:v", "libx264", "-pix_fmt", "yuv420p", "-an",
                silentShort.path
            ]
        )
        #expect(genSilent.exitCode == 0)

        let (_, silentResults) = try await RefractEngine.shared.processFile(
            inputURL: silentShort,
            outputDirectory: tempDir.appendingPathComponent("out_silent", isDirectory: true),
            preset: .soft,
            copies: 1,
            baseSeed: 77
        )
        #expect(silentResults.count == 1)
        #expect(silentResults[0].verification.isBinaryUnique)

        // 3. Synthetic 10-bit HLG HDR clip (verifies HDR -> SDR bt709 safe path)
        let hdrClip = tempDir.appendingPathComponent("iphone_hdr.mov")
        let genHDR = try await ProcessRunner.runCapture(
            executable: caps.ffmpegURL,
            arguments: [
                "-y", "-hide_banner", "-loglevel", "error",
                "-f", "lavfi", "-i", "testsrc2=size=640x360:rate=30:duration=2",
                "-c:v", "libx264", "-pix_fmt", "yuv420p10le",
                "-color_primaries", "bt2020", "-color_trc", "arib-std-b67", "-colorspace", "bt2020nc",
                hdrClip.path
            ]
        )
        #expect(genHDR.exitCode == 0)

        let (hdrProbe, hdrResults) = try await RefractEngine.shared.processFile(
            inputURL: hdrClip,
            outputDirectory: tempDir.appendingPathComponent("out_hdr", isDirectory: true),
            preset: .balanced,
            copies: 1,
            baseSeed: 55
        )
        #expect(hdrProbe.isHDR)
        #expect(hdrResults.count == 1)
        let hdrOutProbe = try await MediaProber.probe(url: hdrResults[0].outputURL, capabilities: caps)
        #expect(hdrOutProbe.pixelFormat == "yuv420p")
        #expect(!hdrOutProbe.isHDR)
    }

    @Test("Loopback bridge enforces Origin, 1-click pairing, chunked upload, and Range downloads")
    func testBridgeAuthOriginPairingChunkedUploadAndRangeDownload() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("refract-bridge-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let server = BridgeServer(
            token: "test-secret-token-0123456789abcdef0123456789abcdef",
            cacheDirectory: tempDir.appendingPathComponent("cache", isDirectory: true),
            pairingApprover: { prompt in
                prompt.extensionName == "Refract for Chrome"
            }
        )
        let port = try await server.start(preferredPort: 48200)
        defer { Task { await server.stop() } }

        let baseURL = URL(string: "http://127.0.0.1:\(port)")!
        let extOrigin = "chrome-extension://abcdefghijklmnop"

        // 1. Forbidden web origin rejected with 403
        var badOriginReq = URLRequest(url: baseURL.appendingPathComponent("v1/health"))
        badOriginReq.setValue("https://evil.example.com", forHTTPHeaderField: "Origin")
        let (_, badOriginResp) = try await URLSession.shared.data(for: badOriginReq)
        #expect((badOriginResp as? HTTPURLResponse)?.statusCode == 403)

        // 2. Unauthorized config call rejected with 401
        var unauthReq = URLRequest(url: baseURL.appendingPathComponent("v1/config"))
        unauthReq.setValue(extOrigin, forHTTPHeaderField: "Origin")
        let (_, unauthResp) = try await URLSession.shared.data(for: unauthReq)
        #expect((unauthResp as? HTTPURLResponse)?.statusCode == 401)

        // 3. 1-Click Pairing succeeds and returns token
        var pairReq = URLRequest(url: baseURL.appendingPathComponent("v1/pair/request"))
        pairReq.httpMethod = "POST"
        pairReq.setValue(extOrigin, forHTTPHeaderField: "Origin")
        pairReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        pairReq.httpBody = try JSONEncoder().encode(PairingRequestPayload(
            extensionId: "abcdefghijklmnop",
            extensionName: "Refract for Chrome"
        ))
        let (pairData, pairResp) = try await URLSession.shared.data(for: pairReq)
        #expect((pairResp as? HTTPURLResponse)?.statusCode == 200)
        let pairObj = try JSONDecoder().decode([String: String].self, from: pairData)
        let token = try #require(pairObj["token"])

        // 4. Create job + chunked binary upload + start + poll + Range download on a real JPEG
        let fixtureURL = tempDir.appendingPathComponent("upload_photo.jpg")
        try createRichTestJPEGWithEXIF(at: fixtureURL, width: 400, height: 500)
        let fixtureData = try Data(contentsOf: fixtureURL)

        var createReq = URLRequest(url: baseURL.appendingPathComponent("v1/jobs"))
        createReq.httpMethod = "POST"
        createReq.setValue(extOrigin, forHTTPHeaderField: "Origin")
        createReq.setValue(token, forHTTPHeaderField: "X-Refract-Token")
        createReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        createReq.httpBody = try JSONEncoder().encode(BridgeCreateJobRequest(
            filename: "upload_photo.jpg",
            mediaKind: .image,
            preset: .balanced,
            copies: 1,
            totalBytes: Int64(fixtureData.count),
            namingMode: .cameraStyle
        ))
        let (createData, createResp) = try await URLSession.shared.data(for: createReq)
        #expect((createResp as? HTTPURLResponse)?.statusCode == 201)
        let created = try JSONDecoder().decode(BridgeCreateJobResponse.self, from: createData)

        let mid = fixtureData.count / 2
        for (idx, slice) in [fixtureData[..<mid], fixtureData[mid...]].enumerated() {
            var putReq = URLRequest(url: baseURL.appendingPathComponent("v1/jobs/\(created.jobId)/chunks/\(idx)"))
            putReq.httpMethod = "PUT"
            putReq.setValue(extOrigin, forHTTPHeaderField: "Origin")
            putReq.setValue(token, forHTTPHeaderField: "X-Refract-Token")
            putReq.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            putReq.httpBody = Data(slice)
            let (_, putResp) = try await URLSession.shared.data(for: putReq)
            #expect((putResp as? HTTPURLResponse)?.statusCode == 200)
        }

        var startReq = URLRequest(url: baseURL.appendingPathComponent("v1/jobs/\(created.jobId)/start"))
        startReq.httpMethod = "POST"
        startReq.setValue(extOrigin, forHTTPHeaderField: "Origin")
        startReq.setValue(token, forHTTPHeaderField: "X-Refract-Token")
        let (_, startResp) = try await URLSession.shared.data(for: startReq)
        #expect((startResp as? HTTPURLResponse)?.statusCode == 202)

        var finalStatus: BridgeJobStatusResponse?
        for _ in 0..<50 {
            var pollReq = URLRequest(url: baseURL.appendingPathComponent("v1/jobs/\(created.jobId)"))
            pollReq.setValue(extOrigin, forHTTPHeaderField: "Origin")
            pollReq.setValue(token, forHTTPHeaderField: "X-Refract-Token")
            let (pollData, _) = try await URLSession.shared.data(for: pollReq)
            let st = try JSONDecoder().decode(BridgeJobStatusResponse.self, from: pollData)
            if st.status == .completed || st.status == .failed {
                finalStatus = st
                break
            }
            try await Task.sleep(for: .milliseconds(100))
        }

        let completed = try #require(finalStatus)
        #expect(completed.status == .completed)
        #expect(completed.files.count == 1)
        #expect(completed.files[0].filename.hasPrefix("IMG_"))
        #expect(completed.files[0].verification.isBinaryUnique)

        var rangeReq = URLRequest(url: baseURL.appendingPathComponent("v1/jobs/\(created.jobId)/files/0"))
        rangeReq.setValue(extOrigin, forHTTPHeaderField: "Origin")
        rangeReq.setValue(token, forHTTPHeaderField: "X-Refract-Token")
        rangeReq.setValue("bytes=0-1023", forHTTPHeaderField: "Range")
        let (partialData, partialResp) = try await URLSession.shared.data(for: rangeReq)
        #expect((partialResp as? HTTPURLResponse)?.statusCode == 206)
        #expect(partialData.count == 1024)

        var delReq = URLRequest(url: baseURL.appendingPathComponent("v1/jobs/\(created.jobId)"))
        delReq.httpMethod = "DELETE"
        delReq.setValue(extOrigin, forHTTPHeaderField: "Origin")
        delReq.setValue(token, forHTTPHeaderField: "X-Refract-Token")
        let (_, delResp) = try await URLSession.shared.data(for: delReq)
        #expect((delResp as? HTTPURLResponse)?.statusCode == 204)
    }

    private func createRichTestJPEGWithEXIF(at url: URL, width: Int, height: Int) throws {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let idx = (y * width + x) * 4
                let checker = ((x / 32) + (y / 32)) % 2 == 0
                bytes[idx + 0] = UInt8((x * 255) / max(1, width))
                bytes[idx + 1] = UInt8((y * 255) / max(1, height))
                bytes[idx + 2] = checker ? 210 : 75
                bytes[idx + 3] = 255
            }
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let cgImage = ctx.makeImage() else {
            throw RefractError.imageEncodeFailed("Could not synthesize fixture image")
        }

        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw RefractError.imageEncodeFailed("Could not open JPEG dest")
        }
        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.92,
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFSoftware: "Adobe Photoshop 2026 Secret",
                kCGImagePropertyTIFFMake: "Canon"
            ],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifUserComment: "original-private-exif-marker"
            ]
        ]
        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        #expect(CGImageDestinationFinalize(dest))
    }
}
