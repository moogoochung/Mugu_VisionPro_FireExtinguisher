import SwiftUI
import RealityKit
import ARKit

struct ImmersiveView: View {
    @State private var extinguisher = Entity()
    @State private var nozzlePivot  = Entity()
    @State private var nozzleMesh   = ModelEntity(
        mesh: .generateBox(width: 0.025, height: 0.025, depth: 0.16),
        materials: [SimpleMaterial(color: .gray, isMetallic: true)]
    )
    @State private var lever = ModelEntity(
        mesh: .generateBox(width: 0.10, height: 0.025, depth: 0.04),
        materials: [SimpleMaterial(color: .black, isMetallic: false)]
    )
    @State private var pin = ModelEntity(
        mesh: .generateBox(width: 0.06, height: 0.012, depth: 0.012),
        materials: [SimpleMaterial(color: .yellow, isMetallic: true)]
    )
    @State private var sprayEmitter = Entity()
    @State private var pinPulled = false

    var body: some View {
        RealityView { content in
            let body = ModelEntity(mesh: .generateCylinder(height: 0.4, radius: 0.06),
                                   materials: [SimpleMaterial(color: .red, isMetallic: false)])
            let neck = ModelEntity(mesh: .generateCylinder(height: 0.06, radius: 0.03),
                                   materials: [SimpleMaterial(color: .darkGray, isMetallic: true)])
            neck.position = [0, 0.23, 0]
            lever.position = [0, 0.27, 0.02]
            pin.position   = [0.07, 0.25, 0]

            nozzleMesh.position  = [0, 0, 0.08]
            nozzlePivot.position = [0.04, 0.2, 0.06]
            nozzlePivot.addChild(nozzleMesh)

            // 레이저: 노즐 조준 방향 표시 (피벗 +z 따라감)
            let laser = ModelEntity(
                mesh: .generateCone(height: 2.0, radius: 0.3),
                materials: [UnlitMaterial(color: .red)]
            )
            laser.components.set(OpacityComponent(opacity: 0.12))          // ★ 연하게 (0~1, 더 연하게 하려면 ↓)
            laser.orientation = simd_quatf(angle: -.pi/2, axis: [1, 0, 0]) // 좁은 끝=노즐, 넓은 끝=앞으로
            laser.position = [0, 0, 1.0]
            nozzlePivot.addChild(laser)

            // 분사 파티클 (노즐 끝)
            var pe = ParticleEmitterComponent()
            pe.emitterShape = .cone
            pe.emitterShapeSize = [0.08, 0.08, 0.08]   // 0.02 → 0.08, 콘 더 넓게
            pe.birthDirection = .local
            pe.emissionDirection = [0, 1, 0]
            pe.speed = 1.2
            pe.mainEmitter.birthRate = 800
            pe.mainEmitter.size = 0.02
            pe.mainEmitter.lifeSpan = 0.6
            pe.mainEmitter.color = .evolving(start: .single(.white), end: .single(.gray))
            pe.isEmitting = false
            sprayEmitter.components.set(pe)
            sprayEmitter.position = [0, 0, 0.1]
            sprayEmitter.orientation = simd_quatf(angle: .pi/2, axis: [1, 0, 0]) // +y를 노즐 앞(+z)으로
            nozzleMesh.addChild(sprayEmitter)

            extinguisher.addChild(body); extinguisher.addChild(neck)
            extinguisher.addChild(lever); extinguisher.addChild(pin)
            extinguisher.addChild(nozzlePivot)
            extinguisher.position = [0, 1.2, -0.6]
            content.add(extinguisher)
        }
        .task { await runHandTracking() }
    }

    func jointWorld(_ n: HandSkeleton.JointName, _ s: HandSkeleton, _ o: simd_float4x4) -> SIMD3<Float> {
        let m = o * s.joint(n).anchorFromJointTransform
        return SIMD3<Float>(m.columns.3.x, m.columns.3.y, m.columns.3.z)
    }
    func setSpray(_ on: Bool) {
        guard var pe = sprayEmitter.components[ParticleEmitterComponent.self] else { return }
        if pe.isEmitting != on { pe.isEmitting = on; sprayEmitter.components.set(pe) }
    }

    func runHandTracking() async {
        let session = ARKitSession()
        let provider = HandTrackingProvider()
        await session.requestAuthorization(for: [.handTracking])
        do { try await session.run([provider]) }
        catch { print("세션 시작 실패:", error); return }

        var grabbed: [HandAnchor.Chirality: String] = [:]   // 손별로 뭘 잡았나
        var bodyOffset = matrix_identity_float4x4
        var pinGrabStart: [HandAnchor.Chirality: SIMD3<Float>] = [:]

        for await update in provider.anchorUpdates {
            let hand = update.anchor
            guard hand.isTracked, let skeleton = hand.handSkeleton else { continue }
            let chir = hand.chirality
            let origin = hand.originFromAnchorTransform

            let wrist = jointWorld(.wrist, skeleton, origin)
            let palm  = jointWorld(.middleFingerKnuckle, skeleton, origin)
            let tips: [HandSkeleton.JointName] = [.indexFingerTip, .middleFingerTip, .ringFingerTip, .littleFingerTip]
            let avg = tips.map { distance(jointWorld($0, skeleton, origin), wrist) }.reduce(0, +) / Float(tips.count)
            let isGripping = avg < 0.12                            // ★ 쥠 임계값 튜닝
            let handMat = origin * skeleton.joint(.wrist).anchorFromJointTransform

            if !isGripping {
                grabbed[chir] = nil
                pinGrabStart[chir] = nil
            } else {
                if grabbed[chir] == nil {
                    let parts: [(String, SIMD3<Float>)] = [
                        ("pin", pin.position(relativeTo: nil)),
                        ("body", extinguisher.position(relativeTo: nil)),
                        ("nozzle", nozzleMesh.position(relativeTo: nil)),
                        ("lever", lever.position(relativeTo: nil)),
                    ]
                    if let near = parts.min(by: { distance($0.1, palm) < distance($1.1, palm) }),
                       distance(near.1, palm) < 0.2, !grabbed.values.contains(near.0) {
                        grabbed[chir] = near.0
                        if near.0 == "body" { bodyOffset = handMat.inverse * extinguisher.transformMatrix(relativeTo: nil) }
                        if near.0 == "pin"  { pinGrabStart[chir] = palm }
                    }
                }
                switch grabbed[chir] {
                case "body":
                    extinguisher.setTransformMatrix(handMat * bodyOffset, relativeTo: nil)
                case "nozzle":
                    let toHand = palm - nozzlePivot.position(relativeTo: nil)
                    if length(toHand) > 0.001 {
                        nozzlePivot.setOrientation(simd_quatf(from: [0,0,1], to: normalize(toHand)), relativeTo: nil)
                    }
                case "pin":
                    if !pinPulled, let s = pinGrabStart[chir], distance(palm, s) > 0.08 {
                        pinPulled = true; pin.isEnabled = false; print("핀 뽑힘")
                    }
                default: break
                }
            }
            setSpray(pinPulled && grabbed.values.contains("lever"))   // 핀 뽑힘 + 레버 쥠 → 분사
        }
    }
}

struct LaunchView: View {
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace

    var body: some View {
        Button("소화기 공간 들어가기") {
            Task {
                await openImmersiveSpace(id: "ExtinguisherSpace")
            }
        }
        .padding()
    }
}
