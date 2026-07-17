//
//  ContentView.swift
//  FloorDetection
//

import ARKit
import SwiftUI

struct ContentView: View {

    @State private var arServiceContainer = ARServiceContainer()

    private var floorState: FloorDetectionState {
        arServiceContainer.floorDetection.state
    }

    private var featurePointCloud: FeaturePointCloudService {
        arServiceContainer.featurePointCloud
    }

    var body: some View {
        @Bindable var pointCloudService = arServiceContainer.featurePointCloud

        ZStack(alignment: .top) {
            ARViewContainer(arServiceContainer: arServiceContainer)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 12) {
                statusCard
                featurePointControls(
                    showFramePoints: $pointCloudService.showFrameFeaturePoints,
                    showWorldMapPoints: $pointCloudService.showWorldMapFeaturePoints
                )

                if !floorState.floorDetected {
                    instructionCard
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 56)
        }
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(floorState.floorDetected ? Color.green : Color.orange)
                    .frame(width: 10, height: 10)

                Text(floorState.floorDetected ? "Floor detected" : "Scanning…")
                    .font(.headline)
            }

            Text(floorState.statusText)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            if let floorHeight = floorState.floorHeight {
                Text(String(format: "Floor height: %.2f m", floorHeight))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func featurePointControls(
        showFramePoints: Binding<Bool>,
        showWorldMapPoints: Binding<Bool>
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sparse feature points")
                .font(.subheadline.weight(.semibold))

            Toggle(isOn: showFramePoints) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Frame points (blue)", systemImage: "circle.fill")
                        .foregroundStyle(.blue)
                    Text("\(featurePointCloud.framePointCount) points from ARFrame.rawFeaturePoints")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Toggle(isOn: showWorldMapPoints) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("World map points (white)", systemImage: "circle.fill")
                        .foregroundStyle(.white)
                    Text("\(featurePointCloud.worldMapPointCount) points from ARWorldMap.rawFeaturePoints")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Text("World map status: \(mappingStatusLabel(featurePointCloud.worldMappingStatus))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .toggleStyle(.switch)
    }

    private var instructionCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("How to scan")
                .font(.subheadline.weight(.semibold))

            Text("1. Point the camera at floors and walls")
            Text("2. Move the phone slowly to scan horizontal and vertical surfaces")
            Text("3. Keep the room well lit")
            Text("4. Walk around to build the white world-map point cloud")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func mappingStatusLabel(_ status: ARFrame.WorldMappingStatus) -> String {
        switch status {
        case .notAvailable:
            return "not available"
        case .limited:
            return "limited"
        case .extending:
            return "extending"
        case .mapped:
            return "mapped"
        @unknown default:
            return "unknown"
        }
    }
}

#Preview {
    ContentView()
}
