import AppKit
import SwiftUI

struct SidePanelView: View {
    let map: DeviceMap
    let bindings: [String: Action]
    let accent: Color
    let ink: Color
    @ObservedObject var selection: KeySelection
    let profileNames: [UUID: String]
    let macroNames: [UUID: String]
    var ownLayerKeys: Set<String>? = nil

    private var s: CGFloat { Metrics.layoutScale }

    private static let iconSize: CGFloat = 50
    private static let rowPadH: CGFloat = 8
    private static let rowPadV: CGFloat = 4
    private static let dotOrbit = iconSize / 2 + Metrics.dpadGap + Metrics.dotRingRadius
    private static let dotOuter = dotOrbit + Metrics.dotRingRadius
    private static let hubHalfWidth = dotOuter + Metrics.dpadGap - rowPadH
    private static let textLineSlack: CGFloat = 3.5
    private static let hubHalfHeight = dotOuter + Metrics.dpadGap - rowPadV - textLineSlack
    private static let iconCache = NSCache<NSString, NSImage>()

    private static func icon(_ file: String) -> NSImage? {
        let key = file as NSString
        if let cached = iconCache.object(forKey: key) { return cached }
        guard let url = DeviceMap.imageURL(file), let loaded = NSImage(contentsOf: url) else {
            return nil
        }
        iconCache.setObject(loaded, forKey: key)
        return loaded
    }

    var body: some View {
        VStack(spacing: 0) {
            card { wheelBlock }
            Spacer(minLength: Metrics.backLayerGap * s)
            card { dpadBlock }
        }
        .frame(width: Metrics.sidePanelWidth * s,
               height: map.layout.deviceBox.height * s)
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(.vertical, Metrics.cardPadding * s)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: Theme.blockRadius)
                    .fill(Theme.sideCardBackground)
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.blockRadius)
                            .strokeBorder(Theme.cardOutline,
                                          lineWidth: Metrics.sideCardOutlineWidth)
                    )
            )
    }

    private var wheelBlock: some View {
        HStack(spacing: 0) {
            wheelIcon
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, wheelHalfGap)

            VStack(alignment: .leading, spacing: 6 * s) {
                row(key(.other, .up), maxWidth: Metrics.sideRowMaxWidthWheel)
                row(key(.other, .click), maxWidth: Metrics.sideRowMaxWidthWheel)
                row(key(.other, .down), maxWidth: Metrics.sideRowMaxWidthWheel)
            }
            .frame(maxWidth: Metrics.sideRowMaxWidthWheel, alignment: .leading)
            .padding(.leading, wheelHalfGap - Self.rowPadH * s)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var wheelHalfGap: CGFloat { Metrics.dpadGap * s }

    private var wheelIcon: some View {
        ZStack {
            if let image = Self.icon(map.sidePanel.wheelImage) {
                Image(nsImage: image)
                    .resizable()
                    .frame(width: 26 * s, height: Self.iconSize * s)
            }
            VStack(spacing: 0) {
                dot(key(.other, .up))
                Spacer(minLength: 0)
                dot(key(.other, .click))
                Spacer(minLength: 0)
                dot(key(.other, .down))
            }
            .frame(height: 44 * s)
        }
    }

    private var dpadBlock: some View {
        VStack(spacing: 0) {
            cell(.up, width: Metrics.sideRowMaxWidthWheel)
            HStack(spacing: 0) {
                cell(.left, width: sideCellWidth, frameAlignment: .trailing)
                dpadIcon
                cell(.right, width: sideCellWidth, frameAlignment: .leading)
            }
            cell(.down, width: Metrics.sideRowMaxWidthWheel)
        }
    }

    private var sideCellWidth: CGFloat {
        let available = (Metrics.sidePanelWidth * s - Self.hubHalfWidth * 2 * s) / 2
        return min(Metrics.sideRowMaxWidthCell, available)
    }

    private func cell(_ slot: DeviceMap.Slot, width: CGFloat,
                      frameAlignment: Alignment? = nil) -> some View {
        row(key(.dpad, slot), alignment: .center, frameAlignment: frameAlignment)
            .frame(width: width)
    }

    private var dpadIcon: some View {
        ZStack {
            if let image = Self.icon(map.sidePanel.dpadImage) {
                Image(nsImage: image)
                    .resizable()
                    .frame(width: Self.iconSize * s, height: Self.iconSize * s)
            }
            dot(key(.dpad, .up)).offset(y: -Self.dotOrbit * s)
            dot(key(.dpad, .down)).offset(y: Self.dotOrbit * s)
            dot(key(.dpad, .left)).offset(x: -Self.dotOrbit * s)
            dot(key(.dpad, .right)).offset(x: Self.dotOrbit * s)
        }
        .frame(width: Self.hubHalfWidth * 2 * s, height: Self.hubHalfHeight * 2 * s)
    }

    private func key(_ group: DeviceMap.Group, _ slot: DeviceMap.Slot) -> DeviceMap.Key? {
        map.key(group: group, slot: slot)
    }

    @ViewBuilder
    private func dot(_ key: DeviceMap.Key?) -> some View {
        if let key {
            let state = KeyAssignment.displayState(bindings[key.name], for: key,
                                                   ownLayerKeys: ownLayerKeys)
            let hot = selection.hovered == key.name || selection.selected == key.name
            Circle()
                .fill(hot ? Color.white : (state == .assigned ? ink : Theme.dotIdle))
                .frame(width: Metrics.dotRadius * 2 * s, height: Metrics.dotRadius * 2 * s)
                .shadow(color: hot || state != .assigned ? .clear : accent,
                        radius: Metrics.sideDotGlowRadius)
                .overlay(
                    Circle()
                        .stroke(hot ? Color.white : .clear, lineWidth: 1 * s)
                        .frame(width: Metrics.dotRingRadius * 2 * s,
                               height: Metrics.dotRingRadius * 2 * s)
                )
                .animation(.easeOut(duration: Theme.transition), value: hot)
        }
    }

    @ViewBuilder
    private func row(_ key: DeviceMap.Key?,
                     alignment: Alignment = .leading,
                     frameAlignment: Alignment? = nil,
                     maxWidth: CGFloat? = nil) -> some View {
        if let key {
            let action = bindings[key.name]
            let state = KeyAssignment.displayState(action, for: key,
                                                   ownLayerKeys: ownLayerKeys)
            let hovered = selection.hovered == key.name
            let selected = selection.selected == key.name

            let assignment = Text(KeyAssignment.displayName(action, for: key,
                                                           profileNames: profileNames,
                                                           macroNames: macroNames))
                .font(.system(size: Metrics.sideActionFontSize,
                              weight: state == .assigned ? .semibold : .regular))
                .foregroundStyle(actionColor(state))
                .lineLimit(1)
                .truncationMode(.tail)
                .shadow(color: state == .assigned
                        ? accent.opacity(Metrics.sideTextGlowOpacity) : .clear,
                        radius: Metrics.sideTextGlowRadius)
            let name = Text(key.label)
                .font(.system(size: Metrics.sideDirectionFontSize))
                .foregroundStyle(Theme.mutedText)
                .lineLimit(1)
                .truncationMode(.tail)

            VStack(alignment: alignment.horizontal,
                   spacing: Metrics.sideRowTextSpacing) {
                assignment
                name
            }
            .padding(.horizontal, Self.rowPadH * s)
            .padding(.vertical, Self.rowPadV * s)
            .background(
                RoundedRectangle(cornerRadius: Theme.rowRadius)
                    .fill(selected ? Theme.rowSelected : (hovered ? Theme.rowHover : .clear))
            )
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { selection.hover(key.name) } else { selection.endHover(key.name) }
            }
            .onTapGesture { selection.toggle(key.name) }
            .frame(maxWidth: maxWidth ?? .infinity,
                   alignment: frameAlignment ?? alignment)
            .animation(.easeOut(duration: Theme.transition), value: hovered)
        }
    }

    private func actionColor(_ state: BindingState) -> Color {
        switch state {
        case .assigned: return ink
        case .factory: return Theme.cardFactoryText
        case .disabled: return Theme.disabledText
        }
    }
}
