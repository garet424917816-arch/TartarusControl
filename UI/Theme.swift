import AppKit
import SwiftUI

enum Theme {
    static let windowBackground = Color(hex: 0x282828)
    static let chrome = RGB(red: 0x1D, green: 0x1D, blue: 0x1F)
    static let panelBackground = Color(chrome)
    static let menuBackground = Color(chrome)

    static let primaryText = Color(hex: 0xECECEE)
    static let secondaryText = Color(hex: 0xA9A9AE)
    static let mutedText = Color(hex: 0x8F8F95)
    static let disabledText = Color(hex: 0x85858B)
    static let warning = Color(hex: 0xFFB340)

    static let border = Color(hex: 0x5D5D5D)
    static let controlOutline = Color.white.opacity(0.075)
    static let separator = Color(hex: 0x111111)
    static let fieldBackground = Color(hex: 0x38383B)
    static let rowHover = Color(hex: 0x333336)
    static let rowSelected = Color(hex: 0x101011)
    static let rowDivider = Color(hex: 0x4A4A4E)
    static let sideCardBackground = Color(hex: 0x141415).opacity(0.42)
    static let cardOutline = Color.white.opacity(0.045)

    static let lightingCardBackground = Color(hex: 0x151516)
    static let lightingCardOutline = Color.white.opacity(0.05)

    static let effectChoiceBackground = Color(hex: 0x252528)
    static let effectChoiceHover = Color(hex: 0x2E2E32)
    static let effectChoiceSelectedTop = Color(hex: 0x3E3E43)
    static let effectChoiceSelectedBottom = Color(hex: 0x2E2E32)
    static let effectChoiceText = Color(hex: 0xC9C9CE)
    static let effectChoiceOutlineOpacity: Double = 0.07
    static let effectChoiceSelectedOutlineOpacity: Double = 0.55
    static let effectChoiceSelectedInkTopOpacity: Double = 0.2
    static let effectChoiceSelectedInkBottomOpacity: Double = 0.14
    static let effectChoiceGlowOpacity: Double = 0.16

    static let panelButtonHover = Color(hex: 0x343438)
    static let panelButtonHoverHighlight = Color.white.opacity(0.06)

    static let controlDisabledOpacity: Double = 0.5
    static let colorBlockMutedOpacity: Double = 0.4
    static let colorChipDisabledOpacity: Double = 0.45

    static let stepperHover = Color.white.opacity(0.08)
    static let numberFieldHighlight = Color.white.opacity(0.1)

    static let sliderFillOpacity: Double = 0.22
    static let sliderTickMinor = Color.white.opacity(0.22)
    static let sliderTickMajor = Color.white.opacity(0.42)
    static let sliderBrightHandleOutline = Color.black.opacity(0.6)
    static let sliderBrightHandle = Color.white
    static let sliderBrightTrackStart = Color.black
    static let colorFieldWhite = Color.white
    static let colorFieldWhiteClear = Color.white.opacity(0)
    static let colorMarkerRing = Color.white

    static let colorSwatchOutline = Color.white.opacity(0.16)
    static let colorSwatchHoverOutline = Color.white.opacity(0.65)
    static let colorSwatchSelectedInner = Color.black.opacity(0.35)

    static let colorFieldOutline = Color.white.opacity(0.12)
    static let colorBlockDivider = Color.white.opacity(0.09)

    static let gradientStripOutline = Color.white.opacity(0.16)
    static let gradientMarkerRim = Color(hex: 0xD6D6DA)
    static let gradientMarkerDark = Color.black.opacity(0.6)
    static let gradientMarkerGap = Color(hex: 0x111111)

    static let angleDialTop = Color(hex: 0x434348)
    static let angleDialBottom = Color(hex: 0x2D2D31)
    static let angleDialRim = Color(hex: 0x111113)
    static let angleDialOuterRim = Color.white.opacity(0.13)
    static let angleDialHighlight = Color.white.opacity(0.13)
    static let angleDialShadow = Color.black.opacity(0.6)

    static let macroStepHandle = Color(hex: 0x66666B)
    static let macroCheckboxBackground = Color(hex: 0x111113)
    static let macroCheckboxCheckedBase = Color(hex: 0x1A1A1C)
    static let macroCheckboxOutline = Color.white.opacity(0.2)
    static let macroStepButtonHover = Color.white.opacity(0.1)
    static let macroDragPlateOutline = Color.white.opacity(0.14)
    static let macroDragPlateShadow = Color.black.opacity(0.5)
    static let cardButtonBackground = Color(hex: 0x2C2C2F)
    static let tooltipBackground = Color(hex: 0x000000)
    static let cardFactoryText = Color(hex: 0xB9B9BE)
    static let dotIdle = Color(hex: 0x66666B)

    static let ok = Color(hex: 0x30D158)
    static let fieldHighlight = Color.white.opacity(0.1)
    static let fieldArrow = Color(hex: 0xC8C8CC)
    static let toggleTrack = Color(hex: 0x111113)
    static let toggleTrackOutline = Color.white.opacity(0.13)
    static let toggleThumbTop = Color(hex: 0x434348)
    static let toggleThumbBottom = Color(hex: 0x323236)
    static let toggleMarkOff = Color(hex: 0x77777D)
    static let keycapTop = Color(hex: 0x45454A)
    static let keycapBottom = Color(hex: 0x333337)
    static let keycapShadow = Color(hex: 0x0B0B0C)
    static let keycapOutline = Color.black.opacity(0.5)
    static let keycapHighlight = Color.white.opacity(0.16)

    static let smallRadius: CGFloat = 6
    static let rowRadius: CGFloat = 7
    static let blockRadius: CGFloat = 8

    static let transition: Double = 0.2

    static func accentRGB(for lighting: Profile.Lighting?) -> RGB {
        guard let lighting else {
            let system = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue
            return RGB(red: UInt8((system.redComponent * 255).rounded()),
                       green: UInt8((system.greenComponent * 255).rounded()),
                       blue: UInt8((system.blueComponent * 255).rounded()))
        }
        let color = lighting.displayColor
        var rgb = RGB(red: 0, green: 0, blue: 0)
        rgb.setColor(hue: color.saturation == 0 ? 0 : color.hue,
                     saturation: max(color.saturation, 0.35))
        return rgb
    }
}

enum Metrics {
    static let deviceSize = CGSize(width: 350, height: 450)

    static let layoutScale: CGFloat = 1.3

    static let sidePanelWidth: CGFloat = 300

    static let cardPadding: CGFloat = 23
    static let backLayerGap: CGFloat = 20
    static let sideRowMaxWidthWheel: CGFloat = 178
    static let sideRowMaxWidthCell: CGFloat = 128

    static let keyListWidth: CGFloat = 420
    static let editorWidth: CGFloat = 300

    static let barLabelFontSize: CGFloat = 11
    static let barSubtitleFontSize: CGFloat = 11
    static let barFieldHeight: CGFloat = 24
    static let editorFieldHeight: CGFloat = 28
    static let fieldFontSize: CGFloat = 13
    static let fieldPaddingLeading: CGFloat = 9
    static let fieldPaddingTrailing: CGFloat = 9
    static let fieldArrowSize: CGFloat = 9
    static let fieldArrowSpacing: CGFloat = 4
    static let fieldHighlightHeight: CGFloat = 0.5

    static let statusDotSize: CGFloat = 6
    static let statusDotSpacing: CGFloat = 6
    static let statusFontSize: CGFloat = 12
    static let statusDeviceFontSize: CGFloat = 11
    static let statusSpacing: CGFloat = 14
    static let statusLineSpacing: CGFloat = 1

    static let autoSwitchFontSize: CGFloat = 12
    static let autoSwitchGap: CGFloat = 8
    static let toggleWidth: CGFloat = 46
    static let toggleHeight: CGFloat = 22
    static let toggleRadius: CGFloat = 5
    static let toggleThumbWidth: CGFloat = 21
    static let toggleThumbHeight: CGFloat = 16
    static let toggleThumbRadius: CGFloat = 3
    static let toggleThumbInset: CGFloat = 3
    static let toggleThumbTravel: CGFloat = 19
    static let toggleMarkWidth: CGFloat = 2
    static let toggleMarkHeight: CGFloat = 8
    static let toggleOutlineWidth: CGFloat = 1
    static let toggleHighlightHeight: CGFloat = 1
    static let toggleEnabledOutlineOpacity: Double = 0.75
    static let toggleThumbHighlightOpacity: Double = 0.13
    static let toggleThumbShadowOpacity: Double = 0.6
    static let toggleThumbShadowRadius: CGFloat = 2
    static let toggleThumbShadowOffset: CGFloat = 1
    static let toggleGlowRadius: CGFloat = 8
    static let toggleGlowOpacity: Double = 0.3

    static let buttonHeight: CGFloat = 24
    static let buttonPaddingH: CGFloat = 11
    static let buttonFontSize: CGFloat = 13
    static let buttonOutlineWidth: CGFloat = 1
    static let saveButtonHeight: CGFloat = 28
    static let saveButtonPaddingH: CGFloat = 16
    static let menuButtonWidth: CGFloat = 32
    static let editorActionHeight: CGFloat = 30
    static let editorActionGap: CGFloat = 8
    static let recordGlowRadius: CGFloat = 14
    static let recordGlowOpacity: Double = 0.55
    static let recordOutlineWidth: CGFloat = 1.5
    static let buttonPressedOpacity: Double = 0.8
    static let inkTintEnabled: Double = 0.26
    static let inkTintRecordIdle: Double = 0.11
    static let inkTintRecordActive: Double = 0.38
    static let inkOutlineRecordIdle: Double = 0.4

    static let editorTitleFontSize: CGFloat = 22
    static let editorDescriptionFontSize: CGFloat = 12
    static let editorFieldCaptionFontSize: CGFloat = 11
    static let editorFieldCaptionSpacing: CGFloat = 6
    static let editorActionTextSize: CGFloat = 16
    static let draftStatusFontSize: CGFloat = 12
    static let draftStatusMinHeight: CGFloat = 15
    static let recordNoteFontSize: CGFloat = 11

    static let keycapMinSize: CGFloat = 42
    static let keycapPaddingH: CGFloat = 11
    static let keycapRadius: CGFloat = 8
    static let keycapFontSize: CGFloat = 19
    static let keycapWideFontSize: CGFloat = 14
    static let keycapSpacing: CGFloat = 6
    static let keycapShadowOffset: CGFloat = 1.5
    static let keycapHighlightHeight: CGFloat = 1
    static let keycapOutlineWidth: CGFloat = 1
    static let keycapStepMinWidth: CGFloat = 26
    static let keycapStepHeight: CGFloat = 25
    static let keycapStepPaddingH: CGFloat = 8
    static let keycapStepRadius: CGFloat = 5
    static let keycapStepFontSize: CGFloat = 12.5
    static let recordIconSpacing: CGFloat = 8
    static let modifierRowSpacing: CGFloat = 6
    static let editorControlSpacing: CGFloat = 6
    static let modifierSymbolFontSize: CGFloat = 15
    static let modifierNameFontSize: CGFloat = 10

    static var customizeFullWidth: CGFloat {
        keyListWidth
            + (deviceSize.width + backLayerGap + sidePanelWidth) * layoutScale
            + editorWidth
    }

    static let rowMinHeight: CGFloat = 42
    static let rowIndexWidth: CGFloat = 60

    static let keyListPaddingH: CGFloat = 6
    static let keyListPaddingTop: CGFloat = 4
    static let keyListPaddingBottom: CGFloat = 14
    static let keyListColumnGap: CGFloat = 4
    static let keyListGroupFontSize: CGFloat = 12
    static let keyListGroupTopPadding: CGFloat = 14
    static let keyListGroupBottomPadding: CGFloat = 6
    static let keyListGroupLeading: CGFloat = 12
    static let keyListIndexFontSize: CGFloat = 12
    static let keyListIndexLeading: CGFloat = 12
    static let keyListTypeFontSize: CGFloat = 10
    static let keyListActionFontSize: CGFloat = 13.5
    static let keyListTextSpacing: CGFloat = 1
    static let keyListDividerWidth: CGFloat = 1
    static let keyListDividerHeight: CGFloat = 28
    static let keyListDividerRadius: CGFloat = 1
    static let keyListDividerSpacing: CGFloat = 9

    static let effectButtonSpacing: CGFloat = 6

    static let macroNameFieldMaxWidth: CGFloat = 320

    static let macroStepRowHeight: CGFloat = 36
    static let macroDragMinDistance: CGFloat = 4
    static let macroDragSourceOpacity: Double = 0.35
    static let macroDropLineWidth: CGFloat = 2
    static let effectGridColumnCount = 3
    static let effectSegmentButtonHeight: CGFloat = 30
    static let effectSegmentMinTextScale: CGFloat = 0.8

    static let tabHeight: CGFloat = 30
    static let tabPaddingH: CGFloat = 16
    static let tabSpacing: CGFloat = 4
    static let tabKerning: CGFloat = 0.7
    static let tabFontSize: CGFloat = 12

    static let layerSpacing: CGFloat = 8
    static let layerPaddingH: CGFloat = 16

    static let backLayerTopInset: CGFloat = 20

    static let lightingCardSpacing: CGFloat = 10

    static let menuBarWidth: CGFloat = 300

    static let editorPadding: CGFloat = 16
    static let editorSpacing: CGFloat = 16
    static let modifierButtonHeight: CGFloat = 42

    static let macroStepIconWidth: CGFloat = 20
    static let macroDelayFieldWidth: CGFloat = 76
    static let macroRandomDelayFieldWidth: CGFloat = 76
    static let macroToolbarDelayFieldWidth: CGFloat = 74
    static let macroLibraryColumnCount = 2

    static let macroLibraryPaddingH: CGFloat = 16
    static let macroLibraryPaddingTop: CGFloat = 16
    static let macroLibrarySpacing: CGFloat = 10
    static let macroLibraryFooterPaddingTop: CGFloat = 14
    static let macroLibraryFooterPaddingBottom: CGFloat = 16
    static let macroLibraryFooterNoteSpacing: CGFloat = 7
    static let macroLibraryNoteFontSize: CGFloat = 11
    static let macroSearchHeight: CGFloat = 28
    static let macroSearchIconSize: CGFloat = 14
    static let macroSearchIconLeading: CGFloat = 9
    static let macroSearchLeadingPadding: CGFloat = 28
    static let macroLibraryCardPaddingH: CGFloat = 10
    static let macroLibraryCardPaddingV: CGFloat = 8
    static let macroLibraryCardContentMinHeight: CGFloat = 24

    static let macroEditorPaddingH: CGFloat = 20
    static let macroEditorBottomPadding: CGFloat = 20
    static let macroHeaderPaddingTop: CGFloat = 16
    static let macroHeaderPaddingBottom: CGFloat = 14
    static let macroEmptyPaddingV: CGFloat = 18
    static let macroNameFieldHeight: CGFloat = 32
    static let macroNameFontSize: CGFloat = 16
    static let macroNameFieldPaddingH: CGFloat = 10
    static let macroNameErrorFontSize: CGFloat = 11
    static let macroNameErrorSpacing: CGFloat = 6
    static let macroHeaderLineSpacing: CGFloat = 12
    static let macroLineSpacing: CGFloat = 10
    static let macroDurationFontSize: CGFloat = 12
    static let macroToolbarPaddingV: CGFloat = 14
    static let macroToolbarLineSpacing: CGFloat = 10
    static let macroMessageFontSize: CGFloat = 11
    static let macroRecordButtonHeight: CGFloat = 28
    static let macroRecordPaddingH: CGFloat = 13
    static let macroRecordStopSize: CGFloat = 9
    static let macroDelayModeWidth: CGFloat = 130

    static let macroStepListPadding: CGFloat = 6
    static let macroStepRowSpacing: CGFloat = 8
    static let macroStepRowPaddingH: CGFloat = 10
    static let macroStepRowValueSpacing: CGFloat = 6
    static let macroStepValueFontSize: CGFloat = 13
    static let macroStepHandleWidth: CGFloat = 18
    static let macroStepCheckboxSize: CGFloat = 15
    static let macroStepCheckboxRadius: CGFloat = 4
    static let macroStepCheckboxOutlineWidth: CGFloat = 1
    static let macroStepCheckboxInkTint: Double = 0.3
    static let macroStepCheckboxCheckSize: CGFloat = 9
    static let macroStepActionWidth: CGFloat = 26
    static let macroStepActionHeight: CGFloat = 24
    static let macroStepActionRadius: CGFloat = 5
    static let macroDragPlateHeight: CGFloat = 26
    static let macroDragPlatePaddingH: CGFloat = 10
    static let macroDragPlateSpacing: CGFloat = 7
    static let macroDragPlateFontSize: CGFloat = 12
    static let macroDragPlateLeading: CGFloat = 34
    static let macroDragPlateShadowRadius: CGFloat = 7
    static let macroDragPlateShadowOffset: CGFloat = 5
    static let macroDropLineGlowRadius: CGFloat = 3

    static let keyLightTintOpacity: Double = 0.42
    static let keyLightRimWidth: CGFloat = 1
    static let keyLightRimBlur: CGFloat = 1.7
    static let keyLightRimOpacity: Double = 0.6
    static let keyDisabledOpacity: Double = 0.45
    static let keyHoverStrokeWidth: CGFloat = 1.55
    static let keyHoverStrokeOpacity: Double = 0.65
    static let keySelectedStrokeWidth: CGFloat = 1.9
    static let keySelectedGlowRadius: CGFloat = 2.5

    static let sideCardOutlineWidth: CGFloat = 1
    static let sideActionFontSize: CGFloat = 14
    static let sideDirectionFontSize: CGFloat = 11
    static let sideRowTextSpacing: CGFloat = 1
    static let sideTextGlowRadius: CGFloat = 6
    static let sideTextGlowOpacity: Double = 0.6
    static let sideDotGlowRadius: CGFloat = 7

    static let layerHintHeight: CGFloat = 28
    static let layerHintSpacing: CGFloat = 4
    static let layerHintFontSize: CGFloat = 11
    static let layerHintLineLimit = 2
    static let layerHeight: CGFloat = 28

    static let previewWhiteOpacity: Double = 0.25
    static let previewFireOpacity: Double = 0.25
    static let previewDimOpacity: Double = 0.35

    static let dotRadius: CGFloat = 2.5
    static let dotRingRadius: CGFloat = 5.5

    static let dpadGap: CGFloat = 12

    static let canvasSide: CGFloat = 3660
    static let canvasBorderWidth: CGFloat = 1
    static let canvasFillOpacity: Double = 0.06
    static let canvasBorderOpacity: Double = 0.3

    static let centerPointDiameter: CGFloat = 10
    static let centerPointArrowSize: CGFloat = 15
    static let centerPointOuterRingWidth: CGFloat = 1
    static let centerPointDotDiameter: CGFloat = 3
    static let centerPointShadowRadius: CGFloat = 3
    static let centerPointPulseScale: CGFloat = 4
    static let centerPointPulseWidth: CGFloat = 3
    static let centerPointPulseDuration: Double = 1.6
    static let centerPointRingWidth: CGFloat = 2
    static let centerDragMinimum: CGFloat = 3

    static let canvasZoomStep: CGFloat = 1.25
    static let canvasPreciseScrollPerStep: CGFloat = 30

    static let gradientBarHeight: CGFloat = 22
    static let gradientMarkerDiameter: CGFloat = 11
    static let gradientMarkerSelectedDiameter: CGFloat = 14
    static let gradientEditorSpacing: CGFloat = 8

    static let colorFieldWidth: CGFloat = 228
    static let colorFieldHeight: CGFloat = 136

    static let colorMarkerDiameter: CGFloat = 14
    static let colorMarkerRingWidth: CGFloat = 2
    static let colorMarkerShadowRadius: CGFloat = 2

    static let colorSwatchWidth: CGFloat = 56
    static let colorSwatchHeight: CGFloat = 24
    static let colorChipSize: CGFloat = 24
    static let colorChipSpacing: CGFloat = 6

    static let colorBlockSpacing: CGFloat = 12
    static let colorDividerHeight: CGFloat = 1

    static let separatorWidth: CGFloat = 1

    static let lightingCardPadding: CGFloat = 14
    static let lightingCardInset: CGFloat = 12
    static let lightingCardOutlineWidth: CGFloat = 1
    static var lightingCardInnerWidth: CGFloat {
        editorWidth - 2 * lightingCardInset - 2 * lightingCardPadding
    }

    static let lightingCardTitleFontSize: CGFloat = 12
    static let lightingFieldCaptionFontSize: CGFloat = 11
    static let lightingNoteFontSize: CGFloat = 12
    static let lightingPreviewFontSize: CGFloat = 11
    static let lightingValueFontSize: CGFloat = 12
    static let lightingFieldSpacing: CGFloat = 7
    static let lightingSectionSpacing: CGFloat = 16
    static let lightingHeaderSpacing: CGFloat = 12
    static let lightingUnderSpacing: CGFloat = 12

    static let effectChoiceRadius: CGFloat = 7
    static let effectChoicePaddingH: CGFloat = 6
    static let effectChoiceHeight: CGFloat = 38
    static let effectGridFontSize: CGFloat = 13
    static let effectChoiceFontSize: CGFloat = 12.5
    static let effectChoiceOutlineWidth: CGFloat = 1
    static let effectChoiceGlowRadius: CGFloat = 4.5
    static let effectChoiceGlowInset: CGFloat = 8
    static let effectChoiceUnderlineWidth: CGFloat = 18
    static let effectChoiceUnderlineHeight: CGFloat = 2
    static let effectChoiceUnderlineInset: CGFloat = 4
    static let effectChoiceUnderlineRadius: CGFloat = 1
    static let effectChoiceUnderlineGlowRadius: CGFloat = 3
    static let effectArrowWidth: CGFloat = 42
    static let effectArrowHeight: CGFloat = 34
    static let effectArrowFontSize: CGFloat = 15
    static let effectPatternPadding: CGFloat = 4
    static let effectPatternRadius: CGFloat = 4

    static let panelIconButtonWidth: CGFloat = 28
    static let panelButtonIconSpacing: CGFloat = 7

    static let lightingSwitchFontSize: CGFloat = 13

    static let numberFieldHeight: CGFloat = 24
    static let numberFieldRadius: CGFloat = 6
    static let numberFieldFontSize: CGFloat = 12.5
    static let numberFieldPaddingH: CGFloat = 8
    static let numberFieldFocusOutlineWidth: CGFloat = 1
    static let numberStepperWidth: CGFloat = 20
    static let numberStepperHeight: CGFloat = 24
    static let numberStepperRadius: CGFloat = 6
    static let numberStepperArrowFontSize: CGFloat = 8
    static let numberFieldStepperSpacing: CGFloat = 6

    static let sliderTrackHeight: CGFloat = 22
    static let sliderTrackRadius: CGFloat = 6
    static let sliderHandleWidth: CGFloat = 3
    static let sliderHandleRadius: CGFloat = 1.5
    static let sliderTickWidth: CGFloat = 1
    static let sliderTickMinorHeight: CGFloat = 4
    static let sliderTickMajorHeight: CGFloat = 8
    static let sliderLabelFontSize: CGFloat = 10.5
    static let sliderLabelSpacing: CGFloat = 3
    static let sliderValueFontSize: CGFloat = 12
    static let sliderValueWidth: CGFloat = 38
    static let sliderValueSpacing: CGFloat = 8
    static let sliderNumberFieldWidth: CGFloat = 46
    static let sliderLabelMinGap: CGFloat = 8
    static let sliderHandleOutlineWidth: CGFloat = 1
    static let sliderArrowStepFraction: Double = 0.01

    static let colorPairSpacing: CGFloat = 10
    static let colorSwatchRadius: CGFloat = 6
    static let colorSwatchOutlineWidth: CGFloat = 1
    static let colorSwatchSelectedGap: CGFloat = 2
    static let colorSwatchSelectedRingWidth: CGFloat = 1.5

    static let gradientMarkerRimWidth: CGFloat = 1.5
    static let gradientMarkerDarkWidth: CGFloat = 1
    static let gradientMarkerSelectedGapWidth: CGFloat = 1.5
    static let gradientMarkerSelectedRingWidth: CGFloat = 2
    static let gradientMarkerSelectedDarkWidth: CGFloat = 1
    static let gradientStripOutlineWidth: CGFloat = 1

    static let angleDialSize: CGFloat = 64
    static let angleDialRimWidth: CGFloat = 3
    static let angleDialOuterRimWidth: CGFloat = 1
    static let angleDialMarkerWidth: CGFloat = 3
    static let angleDialMarkerHeight: CGFloat = 13
    static let angleDialMarkerInset: CGFloat = 5
    static let angleDialMarkerRadius: CGFloat = 2
    static let angleDialMarkerGlowRadius: CGFloat = 3
    static let angleDialCenterDiameter: CGFloat = 4
    static let angleDialShadowRadius: CGFloat = 2
    static let angleDialShadowOffset: CGFloat = 2

    static let colorFieldGap: CGFloat = 8
    static let colorFieldCaptionSpacing: CGFloat = 4
    static let colorHexFieldRatio: CGFloat = 1.55
    static var colorHexFieldWidth: CGFloat {
        let gaps = colorFieldGap * 3
        return (lightingCardInnerWidth - gaps) * colorHexFieldRatio
            / (colorHexFieldRatio + 3)
    }
    static let colorTargetFontSize: CGFloat = 13
    static let colorChipRadius: CGFloat = 6
    static let colorChipOutlineWidth: CGFloat = 1
    static let colorChipHoverOutlineWidth: CGFloat = 1.5
}

extension EnvironmentValues {
    var ink: Color {
        get { self[InkColorKey.self] }
        set { self[InkColorKey.self] = newValue }
    }

    var accent: Color {
        get { self[AccentColorKey.self] }
        set { self[AccentColorKey.self] = newValue }
    }
}

private struct InkColorKey: EnvironmentKey {
    static let defaultValue = Color.white
}

private struct AccentColorKey: EnvironmentKey {
    static let defaultValue = Color.white
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }

    init(_ rgb: RGB) {
        self.init(.sRGB,
                  red: Double(rgb.red) / 255,
                  green: Double(rgb.green) / 255,
                  blue: Double(rgb.blue) / 255)
    }
}
