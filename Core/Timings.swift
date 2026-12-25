import CoreGraphics
import Foundation

enum Timings {
    static let engineStatusInterval: TimeInterval = 0.25

    static let keystrokeGap: TimeInterval = 0.008

    static let modifierGap: TimeInterval = 0.008

    static let macroStepGap: TimeInterval = 0.010

    static let macroMaxDelayMs = 60_000
    static let macroMaxRepeatCount = 1_000
    static let macroInterruptionMaxKeys = 4

    static let macroDefaultDelayMs = 50
    static let macroDefaultRandomDelayMs: ClosedRange<Int> = 50...150

    static let profileSwitchDebounce: TimeInterval = 0.180

    static let lightingApplyDelay: TimeInterval = 0.320

    static let lightingCoalesce: TimeInterval = 0.060

    static let lightingResponseDelay: TimeInterval = 0.015

    static let usbControlTimeout: TimeInterval = 0.1

    struct KeyRepeat: Sendable {
        let initialDelay: TimeInterval

        let interval: TimeInterval

        static let fallbackInitialDelay: TimeInterval = 0.25
        static let fallbackInterval: TimeInterval = 0.033

        static func read(from defaults: UserDefaults = .standard) -> KeyRepeat {
            let initialTicks = defaults.double(forKey: "InitialKeyRepeat")
            let repeatTicks = defaults.double(forKey: "KeyRepeat")
            return KeyRepeat(
                initialDelay: initialTicks > 0 ? initialTicks / 60.0 : fallbackInitialDelay,
                interval: repeatTicks > 0 ? repeatTicks / 60.0 : fallbackInterval
            )
        }
    }

    static let repeatCadenceDouble: TimeInterval = 0.008

    static let repeatCadencePause: TimeInterval = 0.060

    static let repeatCadenceSlowPost: TimeInterval = 0.008

    static let holdWatchdog: TimeInterval = 20

    static let holdRecheck: TimeInterval = 1

    static let physicalStateLossLogInterval: TimeInterval = 1

    static let clickSeriesSlop: CGFloat = 4

    static let windowTitleMessagingTimeout: TimeInterval = 0.25

    static let windowTitleRecheckDelays: [TimeInterval] = [0.15, 0.5, 1.2]

    static let windowTitleInitialRetryDelays: [TimeInterval] = [0.15, 0.5, 1.2, 2.5, 5, 10, 20]

    static let instanceHandover: TimeInterval = 1.5

    static let instancePollInterval: TimeInterval = 0.05

    static let deviceSettleDelay: TimeInterval = 0.5

    static let capsLockResetDelay: TimeInterval = 0.05

    static let capsLockResetAttempts = 3

    static let lightingFrameInterval: TimeInterval = 0.050

    static let previewFrameInterval: TimeInterval = 0.050

    enum Preview {
        static let breathingPeriod: TimeInterval = 7.3

        static let spectrumPeriod: TimeInterval = 38.5

        static let waveSecondsPerSpeedStep: TimeInterval = 0.02

        static let flashSlot: TimeInterval = 0.5

        static let flashChance: Double = 0.06

        static let reactiveFadeShort: TimeInterval = 0.8
        static let reactiveFadeMediumShort: TimeInterval = 1.2
        static let reactiveFadeMedium: TimeInterval = 1.7
        static let reactiveFadeLong: TimeInterval = 2.3

        static let starlightFadeShort: TimeInterval = 1.5
        static let starlightFadeMedium: TimeInterval = 2.5
        static let starlightFadeLong: TimeInterval = 3.5
    }

    static let idlePollInterval: TimeInterval = 10

    static let displayOffInputGrace: TimeInterval = 2.0

    static let fireStepInterval: TimeInterval = 0.4

    static let fireStepIntervalFastest: TimeInterval = 0.1

    static let fireStepIntervalSlowest: TimeInterval = 2.0

    enum Fire {
        static let risePerStep: Double = 0.475

        static let longPitch: Double = 2.05
        static let shortPitch: Double = 0.60
        static let shortWeight: Double = 0.75

        static let brightnessGain: Double = 0.25
        static let brightnessFloor: Double = 0.06
        static let brightnessCeiling: Double = 0.92

        static let intensityReference: Double = 1.0

        static let intensityFalloff: Double = 1.0

        static let intensityDepth: Double = 0.75

        static let brightnessRows: [Double] = [95, 114, 122, 128].map { Double($0) / 255 }

        static let rowHeight: [Double] = [0.96, 0.75, 0.50, 0.25]

        static let hueSpread: Double = 0.28
        static let huePitch: Double = 1.30
        static let hueNoiseSeed: UInt64 = 0x5A5A_5A5A_5A5A_5A5A
        static let hueColumnOffset: Int = 70
    }

    static let debugHostEffectDuration: TimeInterval = 60

    enum Wheel {
        static let speedFastest = 0
        static let speedSlowest = 360
        static let speedDefault = 60
    }

    enum Tidal {
        static let speedFastest = 0
        static let speedSlowest = 50
        static let speedDefault = 10

        static let periodPerSpeed: Double = 50
        static let waveNumber: Double = 0.18
        static let foldAngleDegrees: Double = 28
        static let peakHalfWidth: Double = 0.15
        static let secondPeakPhase: Double = 0.5
        static let randomSecondPeakPhase: Double = 0.6

        static let waveRoundShift: Double = 0.5
    }

    enum Wave2 {
        static let speedFastest = 0
        static let speedSlowest = 50
        static let speedDefault = 15
        static let pauseFastest = 0
        static let pauseSlowest = 60
        static let pauseDefault = 0
        static let widthNarrowest = 10
        static let widthWidest = 400
        static let widthDefault = 100
        static let angleDefault = 90

        static let spanColumns: Double = 6.0
        static let spanRows: Double = 4.12

        static let splitCenterColumn: Double = 3.0
        static let splitCenterRow: Double = 2.0

        static let speedTable: [(speed: Int, rate: Double)] = [
            (0, 0), (5, 0.200), (15, 0.610), (50, 2.083),
        ]

        static let factorySecondsPerSpeedStep = Preview.waveSecondsPerSpeedStep

        static let fallbackDirectionWhenVertical: HorizontalDirection = .right
    }

    enum KeyRipple {
        static let speedMinimum: Double = 1
        static let speedMaximum: Double = 9
        static let speedDefault: Double = 5
        static let speedStep: Double = 0.4

        static let widthMinimum: Double = 1.6
        static let widthMaximum: Double = 4.8
        static let widthDefault: Double = 2.4
        static let widthStep: Double = 0.16

        static let ringCountMinimum = 1
        static let ringCountMaximum = 3
        static let ringCountDefault = 2
        static let ringCountStep = 1

        static let minSpacing: Double = 2.6
        static let decay: Double = 0.5
        static let reach: Double = 11.7
        static let maxActive = 48

        static let darkCore: Double = 0.5
        static let darkHold: Double = 0.75
        static let darkGamma: Double = 2.2
    }

    static let tapHealthCheckInterval: TimeInterval = 2.0

    #if DEBUG
    static let debugTapDisableDelay: TimeInterval = 5

    static let debugTapDisabledDuration: TimeInterval = 3
    #endif

    static let tapRearmLimit = 3

    static let tapRearmWindow: TimeInterval = 60

    static let coverageRecheckDelays: [TimeInterval] = [0.25, 1.0]

    static let windowFrameLimit = 4 * 1024 * 1024

    static let windowOutboxLimit = 4 * 1024 * 1024

    static let windowRequestTimeout: TimeInterval = 1

    static let windowReadChunk = 64 * 1024

    static let windowExitFlushLimit: TimeInterval = 0.5

    static let windowProcessPollInterval: TimeInterval = 0.02

    static let windowProcessPollTimeout: TimeInterval = 2
}
