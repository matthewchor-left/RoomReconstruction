//
//  ContentView.swift
//  FloorDetection
//

import ARKit
import SwiftUI

struct ContentView: View {

    @State private var arServiceContainer = ARServiceContainer()
    @State private var isUIVisible = true

    private var planeState: PlaneDetectionState {
        arServiceContainer.planeDetection.state
    }

    private var featurePointCloud: FeaturePointCloudService {
        arServiceContainer.featurePointCloud
    }

    private var objectState: ObjectDetectionState {
        arServiceContainer.objectDetection.state
    }

    var body: some View {
        @Bindable var pointCloudService = arServiceContainer.featurePointCloud

        ZStack {
            ARViewContainer(arServiceContainer: arServiceContainer)
                .ignoresSafeArea()

            if isUIVisible {
                VStack(alignment: .leading, spacing: 12) {
                    objectDetectionCard
                    statusCard
                    planeColorLegend
                    featurePointControls(
                        showFramePoints: $pointCloudService.showFrameFeaturePoints,
                        showWorldMapPoints: $pointCloudService.showWorldMapFeaturePoints
                    )

                    if !planeState.floorDetected {
                        instructionCard
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 56)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .transition(.opacity)
            }

            uiVisibilityButton
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(24)
        }
        .animation(.easeInOut(duration: 0.2), value: isUIVisible)
    }

    private var objectHeadline: String {
        if let detectedObject = objectState.detectedObject {
            return detectedObject.isTracked ? "Playground object" : "Playground object (lost)"
        }
        return objectState.isReferenceObjectLoaded ? "Object detection" : "Object detection (setup error)"
    }

    private var objectStatusColor: Color {
        guard objectState.isDetected else {
            return objectState.isReferenceObjectLoaded ? .gray : .red
        }
        return objectState.detectedObject?.isTracked == true ? .orange : .yellow
    }

    private var uiVisibilityButton: some View {
        Button {
            isUIVisible.toggle()
        } label: {
            Image(systemName: isUIVisible ? "eye.slash.fill" : "eye.fill")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial)
                .clipShape(Circle())
        }
        .accessibilityLabel(isUIVisible ? "Hide UI" : "Show UI")
    }

    private var objectDetectionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(objectStatusColor)
                    .frame(width: 10, height: 10)

                Text(objectHeadline)
                    .font(.headline)
            }

            Text(objectState.statusText)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            if let detectedObject = objectState.detectedObject {
                Text(String(
                    format: "%@  %.1f × %.1f × %.1f cm%@",
                    detectedObject.name,
                    detectedObject.extent.x * 100,
                    detectedObject.extent.y * 100,
                    detectedObject.extent.z * 100,
                    detectedObject.isTracked ? "" : "  (tracking paused)"
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(planeState.floorDetected ? Color.green : Color.orange)
                    .frame(width: 10, height: 10)

                Text(planeState.floorDetected ? "Floor detected" : "Scanning…")
                    .font(.headline)
            }

            Text(planeState.statusText)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            if let floorHeight = planeState.floorHeight {
                Text(String(format: "Plane height: %.2f m", floorHeight))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var planeColorLegend: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Colors")
                .font(.subheadline.weight(.semibold))

            legendRow(color: .orange, label: "Detected object bounding box")
            legendRow(color: .red, label: "Origin +X axis")
            legendRow(color: .green, label: "Origin +Y axis")
            legendRow(color: .blue, label: "Origin +Z axis")

            Text("Plane colors")
                .font(.subheadline.weight(.semibold))
                .padding(.top, 4)

            ForEach(PlaneVisualizationStyle.legendItems, id: \.label) { item in
                legendRow(color: Color(uiColor: item.color), label: item.label)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func legendRow(color: Color, label: String) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(color)
                .frame(width: 10, height: 10)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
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
                        .foregroundStyle(.secondary)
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

            Text("1. Point the camera at the scanned playground object")
            Text("2. Point the camera at floors and walls")
            Text("3. Move the phone slowly to scan horizontal and vertical surfaces")
            Text("4. Keep the room well lit")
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
