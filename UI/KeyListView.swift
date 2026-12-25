import SwiftUI

struct KeyListView: View {
    let map: DeviceMap
    let bindings: [String: Action]
    let ink: Color
    @ObservedObject var selection: KeySelection
    let profileNames: [UUID: String]
    let macroNames: [UUID: String]
    var ownLayerKeys: Set<String>? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(DeviceMap.Group.allCases, id: \.self) { group in
                    let keys = map.keys(in: group)
                    if !keys.isEmpty {
                        Text(groupTitle(group))
                            .font(.system(size: Metrics.keyListGroupFontSize, weight: .semibold))
                            .foregroundStyle(Theme.secondaryText)
                            .padding(.leading, Metrics.keyListGroupLeading)
                            .padding(.top, Metrics.keyListGroupTopPadding)
                            .padding(.bottom, Metrics.keyListGroupBottomPadding)

                        HStack(alignment: .top, spacing: Metrics.keyListColumnGap) {
                            column(map.keys(in: group, column: .left))
                            column(map.keys(in: group, column: .right))
                        }
                    }
                }
            }
            .padding(.horizontal, Metrics.keyListPaddingH)
            .padding(.top, Metrics.keyListPaddingTop)
            .padding(.bottom, Metrics.keyListPaddingBottom)
        }
    }

    private func groupTitle(_ group: DeviceMap.Group) -> String {
        switch group {
        case .dpad: return String(localized: "D-pad")
        case .keypad, .other: return group.title
        }
    }

    private func column(_ keys: [DeviceMap.Key]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(keys, id: \.name) { key in
                row(key)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ key: DeviceMap.Key) -> some View {
        let action = bindings[key.name]
        let state = KeyAssignment.displayState(action, for: key, ownLayerKeys: ownLayerKeys)
        let isSelected = selection.selected == key.name
        let isHovered = selection.hovered == key.name
        let ownDisabled = state == .disabled && ownLayerKeys?.contains(key.name) == true
        let actionColor: Color
        switch state {
        case .assigned: actionColor = ink
        case .factory: actionColor = Theme.primaryText
        case .disabled: actionColor = Theme.disabledText
        }
        let actionWeight: Font.Weight = state == .disabled ? .regular : .medium

        return HStack(spacing: 0) {
            Text(key.label)
                .font(.system(size: Metrics.keyListIndexFontSize).monospacedDigit())
                .foregroundStyle(Theme.mutedText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.leading, Metrics.keyListIndexLeading)
                .frame(width: Metrics.rowIndexWidth, alignment: .leading)

            Rectangle()
                .fill(ownDisabled ? ink : Theme.rowDivider)
                .frame(width: Metrics.keyListDividerWidth,
                       height: Metrics.keyListDividerHeight)
                .clipShape(RoundedRectangle(cornerRadius: Metrics.keyListDividerRadius))
                .padding(.trailing, Metrics.keyListDividerSpacing)

            VStack(alignment: .leading, spacing: Metrics.keyListTextSpacing) {
                Text(KeyAssignment.typeLabel(action, for: key))
                    .font(.system(size: Metrics.keyListTypeFontSize))
                    .foregroundStyle(Theme.mutedText)
                    .lineLimit(1)
                Text(KeyAssignment.displayName(action, for: key,
                                               profileNames: profileNames,
                                               macroNames: macroNames,
                                               shortMouse: true))
                    .font(.system(size: Metrics.keyListActionFontSize, weight: actionWeight))
                    .foregroundStyle(actionColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: Metrics.rowMinHeight)
        .background(
            RoundedRectangle(cornerRadius: Theme.rowRadius)
                .fill(isSelected ? Theme.rowSelected : (isHovered ? Theme.rowHover : .clear))
        )
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { selection.hover(key.name) } else { selection.endHover(key.name) }
        }
        .onTapGesture { selection.toggle(key.name) }
        .animation(.easeOut(duration: Theme.transition), value: isHovered)
    }
}
