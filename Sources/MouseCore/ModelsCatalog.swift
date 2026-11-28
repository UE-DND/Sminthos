// Ported from G-Helper's registered Peripherals/Mouse/Models classes. Each variant inherits
// its parent's capabilities and overrides the properties changed by the original model.
extension MouseCatalog {
  public static let all: [MouseModel] = [
    chakram, chakramWired, chakramCore, chakramX, chakramXWired, gladiusIIOrigin, gladiusII,
    gladiusIIOriginPink, gladiusIIOriginCOD, gladiusIICore, gladiusIIIAimpoint,
    gladiusIIIAimpointWired, gladiusIIIAimpointEva2, gladiusIIIAimpointEva2Wired,
    gladiusIIIAimpointOmni, gladiusIIIWireless, gladiusIIIWired, gladiusIII, gladiusIIWireless,
    harpeAceAimLabEdition, harpeAceAimLabEditionWired, harpeAceAimLabEditionOmni,
    harpeAceExtremeWeird, harpeAceExtremeOmni, harpeAceMiniWired, harpeAceMiniOmni, harpeMiniCore,
    harpeIIAceWired, harpeIIAceWireless, harpeIIExtremeEdition20, kerisIIAceWired, kerisAceIIOmni,
    kerisIIOriginWired, kerisIIOriginOmni, kerisIIOriginKJPWired, kerisIIOriginKJPOmni,
    kerisWireless,
    keris, kerisWirelessWired, kerisWirelessEvaEdition, kerisWirelessEvaEditionWired,
    kerisWirelssAimpoint, kerisWirelssAimpointWired, kerisWirelssAimpointOmni, md200, md301,
    md301Wired, pugio, pugioII, pugioIIWired, spathaX, spathaXWired, strixCarry, strixImpact,
    strixImpactII, strixImpactIIElectroPunk, strixImpactIIMoonlightWhite, strixImpactIII,
    strixImpactIIIWirelessOmni, strixImpactIIWireless, strixImpactIIWirelessWired, tufM3,
    tufM3GenII,
    tufM4Air, tufM4Wirelss, tufM4WirelssCN, txGamingMini, txGamingMiniWired, tufGamingMiniMiku,
    tufGamingMiniMikuWired, tufM5,
  ]

  static let chakram = MouseModel(
    "Chakram", "ROG Chakram (Wireless)", 0x18E5,
    interface: 0, wireless: true
  ) { model in
    model.profileCount = 3
    model.maxDPI = 16_000
    model.dpiStep = 100
    model.permitsDPISelection = false
    model.hasAutoPowerOff = true
    model.hasLowBatteryWarning = true
    model.batteryStep = 25
    model.batteryMax = 100
    model.hasLiftOff = true
    model.hasAngleSnapping = true
    model.hasDebounce = true
    model.hasRGB = true
    model.maxBrightness = 4
    model.lightingZones = [0, 1, 2]
  }

  static let chakramWired = MouseModel(
    "ChakramWired", "ROG Chakram (Wired)", 0x18E3,
    interface: 0, wireless: false, inherits: chakram
  )

  static let chakramCore = MouseModel(
    "ChakramCore", "ROG Chakram Core", 0x1958,
    interface: 0, wireless: false
  ) { model in
    model.profileCount = 3
    model.maxDPI = 16_000
    model.dpiStep = 100
    model.permitsDPISelection = false
    model.hasBattery = false
    model.hasLiftOff = true
    model.hasAngleSnapping = true
    model.hasRGB = true
    model.maxBrightness = 4
    model.lightingZones = [0, 1]
    model.modes = [0, 1, 2, 4]
  }

  static let chakramX = MouseModel(
    "ChakramX", "ROG Chakram X (Wireless)", 0x1A1A,
    interface: 0, wireless: true
  ) { model in
    model.profileCount = 5
    model.maxDPI = 36_000
    model.hasXYDPI = true
    model.hasDPIColors = true
    model.baseRates = [250, 500, 1000]
    model.hasAutoPowerOff = true
    model.hasLowBatteryWarning = true
    model.hasLiftOff = true
    model.hasAngleSnapping = true
    model.hasAngleTuning = true
    model.hasDebounce = true
    model.hasRGB = true
    model.lightingZones = [0, 1, 2]
  }

  static let chakramXWired = MouseModel(
    "ChakramXWired", "ROG Chakram X (Wired)", 0x1A18,
    interface: 0, wireless: false, inherits: chakramX
  ) { model in
    model.baseRates = [250, 500, 1000, 2000, 4000, 8000]
  }

  static let gladiusIIOrigin = MouseModel(
    "GladiusIIOrigin", "Gladius II Origin", 0x1877,
    interface: 2, wireless: false
  ) { model in
    model.performanceLayout = .short
    model.dpiCount = 2
    model.maxDPI = 12_000
    model.dpiStep = 100
    model.hasBattery = false
    model.hasLiftOff = true
    model.hasAngleSnapping = true
    model.hasDebounce = true
    model.hasRGB = true
    model.maxBrightness = 4
    model.lightingZones = [0, 1, 2]
    model.modes = [0, 1, 2, 3, 4, 5]
  }

  static let gladiusII = MouseModel(
    "GladiusII", "Gladius II Origin", 0x1845,
    interface: 2, wireless: false, inherits: gladiusIIOrigin
  ) { model in
    model.profileCount = 3
  }

  static let gladiusIIOriginPink = MouseModel(
    "GladiusIIOriginPink", "Gladius II PNK LTD", 0x18CD,
    interface: 2, wireless: false, inherits: gladiusIIOrigin
  ) { model in
    model.profileCount = 3
    model.lightingZones = [1, 2]
  }

  static let gladiusIIOriginCOD = MouseModel(
    "GladiusIIOriginCOD", "Gladius II Origin COD", 0x18B1,
    interface: 2, wireless: false, inherits: gladiusIIOrigin
  )

  static let gladiusIICore = MouseModel(
    "GladiusIICore", "ROG Gladius II Core", 0x18DD,
    interface: 0, wireless: false, inherits: strixImpactII
  ) { model in
    model.lightingZones = [0, 1]
  }

  static let gladiusIIIAimpoint = MouseModel(
    "GladiusIIIAimpoint", "ROG Gladius III Aimpoint (Wireless)", 0x1A72,
    interface: 0, wireless: true
  ) { model in
    model.profileCount = 5
    model.maxDPI = 36_000
    model.hasXYDPI = true
    model.hasDPIColors = true
    model.supportsBoosterRates = true
    model.hasAutoPowerOff = true
    model.hasLowBatteryWarning = true
    model.hasLiftOff = true
    model.hasAngleSnapping = true
    model.hasAngleTuning = true
    model.hasDebounce = true
    model.hasRGB = true
    model.lightingZones = [0, 1, 2]
  }

  static let gladiusIIIAimpointWired = MouseModel(
    "GladiusIIIAimpointWired", "ROG Gladius III Aimpoint (Wired)", 0x1A70,
    interface: 0, wireless: false, inherits: gladiusIIIAimpoint
  )

  static let gladiusIIIAimpointEva2 = MouseModel(
    "GladiusIIIAimpointEva2", "ROG Gladius III Eva 2 (Wireless)", 0x1B0C,
    interface: 0, wireless: true, inherits: gladiusIIIAimpoint
  ) { model in
    model.lightingZones = [0]
    model.modes = [0, 1, 2, 4, 5, 6]
  }

  static let gladiusIIIAimpointEva2Wired = MouseModel(
    "GladiusIIIAimpointEva2Wired", "ROG Gladius III Eva 2 (Wired)", 0x1B0A,
    interface: 0, wireless: false, inherits: gladiusIIIAimpointEva2
  )

  static let gladiusIIIAimpointOmni = MouseModel(
    "GladiusIIIAimpointOmni", "ROG Gladius III Aimpoint (OMNI)", 0x1ACE,
    interface: 2, wireless: true, reportID: 0x03, inherits: gladiusIIIAimpoint
  ) { model in
    model.packetSize = 64
  }

  static let gladiusIIIWireless = MouseModel(
    "GladiusIIIWireless", "ROG Gladius III (Wireless)", 0x197F,
    interface: 0, wireless: true
  ) { model in
    model.profileCount = 5
    model.maxDPI = 26_000
    model.hasAutoPowerOff = true
    model.hasLowBatteryWarning = true
    model.hasLiftOff = true
    model.hasAngleSnapping = true
    model.hasDebounce = true
    model.hasRGB = true
    model.lightingZones = [0, 1, 2]
  }

  static let gladiusIIIWired = MouseModel(
    "GladiusIIIWired", "ROG Gladius III (Wired)", 0x197D,
    interface: 0, wireless: false, inherits: gladiusIIIWireless
  )

  static let gladiusIII = MouseModel(
    "GladiusIII", "ROG Gladius III", 0x197B,
    interface: 0, wireless: false, inherits: gladiusIIIWireless
  ) { model in
    model.hasBattery = false
    model.hasAutoPowerOff = false
    model.hasLowBatteryWarning = false
    model.modes = [0, 1, 2, 3, 4, 5]
  }

  static let gladiusIIWireless = MouseModel(
    "GladiusIIWireless", "Gladius II Wireless", 0x18A0,
    interface: 2, wireless: true
  ) { model in
    model.performanceLayout = .short
    model.dpiCount = 2
    model.maxDPI = 16_000
    model.dpiStep = 100
    model.hasAutoPowerOff = true
    model.hasLowBatteryWarning = true
    model.batteryStep = 25
    model.hasAngleSnapping = true
    model.hasAngleTuning = true
    model.hasDebounce = true
    model.hasRGB = true
    model.maxBrightness = 4
    model.lightingZones = [0, 1]
    model.modes = [0, 1, 2, 4, 6]
  }

  static let harpeAceAimLabEdition = MouseModel(
    "HarpeAceAimLabEdition", "ROG Harpe Ace Aim Lab Edition (Wireless)", 0x1A94,
    interface: 0, wireless: true
  ) { model in
    model.profileCount = 5
    model.minDPI = 50
    model.maxDPI = 36_000
    model.hasXYDPI = true
    model.hasDPIColors = true
    model.supportsBoosterRates = true
    model.hasAutoPowerOff = true
    model.hasLowBatteryWarning = true
    model.hasLiftOff = true
    model.hasAngleSnapping = true
    model.hasAngleTuning = true
    model.angleMin = -30
    model.angleMax = 30
    model.hasDebounce = true
    model.maxAcceleration = 9
    model.maxDeceleration = 9
    model.hasRGB = true
    model.lightingZones = [1]
    model.modes = [0, 1, 2, 4, 6, 0xF0]
  }

  static let harpeAceAimLabEditionWired = MouseModel(
    "HarpeAceAimLabEditionWired", "ROG Harpe Ace Aim Lab Edition (Wired)", 0x1A92,
    interface: 0, wireless: false, inherits: harpeAceAimLabEdition
  )

  static let harpeAceAimLabEditionOmni = MouseModel(
    "HarpeAceAimLabEditionOmni", "ROG Harpe Ace Aim Lab Edition (OMNI)", 0x1ACE,
    interface: 2, wireless: true, reportID: 0x03, inherits: harpeAceAimLabEdition
  ) { model in
    model.packetSize = 64
  }

  static let harpeAceExtremeWeird = MouseModel(
    "HarpeAceExtremeWeird", "ROG Harpe Ace Extreme (Wired)", 0x1B67,
    interface: 0, wireless: false, inherits: harpeAceAimLabEdition
  ) { model in
    model.maxDPI = 42_000
  }

  static let harpeAceExtremeOmni = MouseModel(
    "HarpeAceExtremeOmni", "ROG Harpe Ace Extreme (OMNI)", 0x1ACE,
    interface: 2, wireless: true, reportID: 0x03, inherits: harpeAceAimLabEdition
  ) { model in
    model.maxDPI = 42_000
    model.packetSize = 64
  }

  static let harpeAceMiniWired = MouseModel(
    "HarpeAceMiniWired", "Harpe Ace Mini (Wired)", 0x1B63,
    interface: 0, wireless: false
  ) { model in
    model.profileCount = 5
    model.maxDPI = 42_000
    model.hasXYDPI = true
    model.hasDPIColors = true
    model.canChangeDPICount = true
    model.supportsBoosterRates = true
    model.hasAutoPowerOff = true
    model.hasLowBatteryWarning = true
    model.hasLiftOff = true
    model.hasAngleSnapping = true
    model.hasAngleTuning = true
    model.angleStep = 5
    model.hasRGB = true
    model.lightingZones = [1]
    model.modes = [0, 1, 2, 4, 6, 0xF0]
    model.packetSize = 64
  }

  static let harpeAceMiniOmni = MouseModel(
    "HarpeAceMiniOmni", "Harpe Ace Mini (OMNI)", 0x1ACE,
    interface: 2, wireless: true, reportID: 0x03, inherits: harpeAceMiniWired
  )

  static let harpeMiniCore = MouseModel(
    "HarpeMiniCore", "ROG Harpe Mini Core", 0x1C8F,
    interface: 0, wireless: false, inherits: harpeAceMiniWired
  ) { model in
    model.maxDPI = 12_000
    model.hasXYDPI = false
    model.hasBattery = false
    model.hasAutoPowerOff = false
    model.hasLowBatteryWarning = false
    model.modes = [0, 1, 2, 4, 0xF0]
  }

  static let harpeIIAceWired = MouseModel(
    "HarpeIIAceWired", "ROG HARPE II ACE (Wired)", 0x1C69,
    interface: 0, wireless: false
  ) { model in
    model.profileCount = 5
    model.maxDPI = 42_000
    model.hasXYDPI = true
    model.hasDPIColors = true
    model.canChangeDPICount = true
    model.baseRates = [125, 250, 500, 1000, 2000, 4000, 8000]
    model.hasAutoPowerOff = true
    model.hasLowBatteryWarning = true
    model.hasLiftOff = true
    model.hasAngleSnapping = true
    model.hasAngleTuning = true
    model.hasMotionSync = true
    model.hasRGB = true
    model.lightingZones = [1]
    model.modes = [0, 1, 2, 4, 6, 0xF0]
    model.packetSize = 64
  }

  static let harpeIIAceWireless = MouseModel(
    "HarpeIIAceWireless", "ROG HARPE II ACE (Wireless)", 0x1AD0,
    interface: 2, wireless: true, reportID: 0x03, inherits: harpeIIAceWired
  ) { model in
    model.hasZoneMode = true
    model.hasSpeedShift = true
  }

  static let harpeIIExtremeEdition20 = MouseModel(
    "HarpeIIExtremeEdition20", "HARPE II EXTREME EDITION 20 (Wireless)", 0x1AD0,
    interface: 2, wireless: true, reportID: 0x03, inherits: harpeIIAceWireless
  ) { model in
    model.maxDPI = 65_000
    model.dpiStep = 1
  }

  static let kerisIIAceWired = MouseModel(
    "KerisIIAceWired", "ROG Keris II Ace (Wired)", 0x1B16,
    interface: 0, wireless: false
  ) { model in
    model.profileCount = 5
    model.maxDPI = 42_000
    model.hasXYDPI = true
    model.hasDPIColors = true
    model.supportsBoosterRates = true
    model.hasAutoPowerOff = true
    model.hasLowBatteryWarning = true
    model.hasLiftOff = true
    model.hasAngleSnapping = true
    model.hasAngleTuning = true
    model.angleStep = 5
    model.hasRGB = true
    model.modes = [0, 1, 2, 4, 6, 0xF0]
  }

  static let kerisAceIIOmni = MouseModel(
    "KerisAceIIOmni", "ROG Keris II Ace (OMNI)", 0x1ACE,
    interface: 2, wireless: true, reportID: 0x03, inherits: kerisIIAceWired
  ) { model in
    model.packetSize = 64
  }

  static let kerisIIOriginWired = MouseModel(
    "KerisIIOriginWired", "ROG Keris II Origin (Wired)", 0x1C0C,
    interface: 0, wireless: false
  ) { model in
    model.profileCount = 5
    model.maxDPI = 42_000
    model.hasXYDPI = true
    model.hasDPIColors = true
    model.canChangeDPICount = true
    model.supportsBoosterRates = true
    model.hasAutoPowerOff = true
    model.hasLowBatteryWarning = true
    model.hasLiftOff = true
    model.hasAngleSnapping = true
    model.hasAngleTuning = true
    model.angleStep = 5
    model.hasRGB = true
    model.lightingZones = [0, 1, 2]
    model.modes = [0, 1, 2, 4, 6, 0xF0]
    model.allModesPerZone = true
    model.packetSize = 64
  }

  static let kerisIIOriginOmni = MouseModel(
    "KerisIIOriginOmni", "ROG Keris II Origin (OMNI)", 0x1ACE,
    interface: 2, wireless: true, reportID: 0x03, inherits: kerisIIOriginWired
  )

  static let kerisIIOriginKJPWired = MouseModel(
    "KerisIIOriginKJPWired", "ROG Keris II Origin KJP (Wired)", 0x1D4C,
    interface: 0, wireless: false, inherits: kerisIIOriginWired
  )

  static let kerisIIOriginKJPOmni = MouseModel(
    "KerisIIOriginKJPOmni", "ROG Keris II Origin KJP (OMNI)", 0x1ACE,
    interface: 2, wireless: true, reportID: 0x03, inherits: kerisIIOriginWired
  )

  static let kerisWireless = MouseModel(
    "KerisWireless", "ROG Keris (Wireless)", 0x1960,
    interface: 0, wireless: true
  ) { model in
    model.profileCount = 3
    model.maxDPI = 16_000
    model.dpiStep = 100
    model.permitsDPISelection = false
    model.hasAutoPowerOff = true
    model.hasLowBatteryWarning = true
    // The warning threshold is encoded in 25% units by this family.
    model.batteryStep = 25
    model.hasLiftOff = true
    model.hasAngleSnapping = true
    model.hasDebounce = true
    model.hasRGB = true
    model.maxBrightness = 4
    model.lightingZones = [0, 1]
    model.modes = [0, 1, 2, 4, 6, 0xF0]
  }

  static let keris = MouseModel(
    "Keris", "ROG Keris", 0x195C,
    interface: 0, wireless: false, inherits: kerisWireless
  ) { model in
    model.hasBattery = false
    model.hasAutoPowerOff = false
    model.hasLowBatteryWarning = false
  }

  static let kerisWirelessWired = MouseModel(
    "KerisWirelessWired", "ROG Keris (Wired)", 0x195E,
    interface: 0, wireless: false, inherits: kerisWireless
  )

  static let kerisWirelessEvaEdition = MouseModel(
    "KerisWirelessEvaEdition", "ROG Keris EVA Edition", 0x1A59,
    interface: 0, wireless: true, inherits: kerisWireless
  )

  static let kerisWirelessEvaEditionWired = MouseModel(
    "KerisWirelessEvaEditionWired", "ROG Keris EVA Edition (Wired)", 0x1A57,
    interface: 0, wireless: false, inherits: kerisWireless
  )

  static let kerisWirelssAimpoint = MouseModel(
    "KerisWirelssAimpoint", "ROG Keris Wireless Aimpoint (Wireless)", 0x1A68,
    interface: 0, wireless: true
  ) { model in
    model.profileCount = 5
    model.maxDPI = 36_000
    model.hasXYDPI = true
    model.hasDPIColors = true
    model.supportsBoosterRates = true
    model.hasAutoPowerOff = true
    model.hasLowBatteryWarning = true
    model.hasLiftOff = true
    model.hasAngleSnapping = true
    model.hasAngleTuning = true
    model.hasDebounce = true
    model.hasRGB = true
    model.modes = [0, 1, 2, 4, 6]
  }

  static let kerisWirelssAimpointWired = MouseModel(
    "KerisWirelssAimpointWired", "ROG Keris Wireless Aimpoint (Wired)", 0x1A66,
    interface: 0, wireless: false, inherits: kerisWirelssAimpoint
  )

  static let kerisWirelssAimpointOmni = MouseModel(
    "KerisWirelssAimpointOmni", "Keris Wireless Aimpoint (OMNI)", 0x1ACE,
    interface: 2, wireless: true, reportID: 0x03, inherits: kerisWirelssAimpoint
  ) { model in
    model.packetSize = 64
  }

  static let md200 = MouseModel(
    "MD200", "ASUS Mouse MD200", 0x1A24,
    interface: 2, wireless: true
  ) { model in
    model.dpiCount = 2
    model.profileCount = 4
    model.maxDPI = 4_200
    model.baseRates = [125, 250]
    model.hasDebounce = true
  }

  static let md301 = MouseModel(
    "MD301", "ProArt Mouse MD301 (Wireless)", 0x1CD3,
    interface: 3, wireless: true
  ) { model in
    model.dpiCount = 3
    model.profileCount = 3
    model.maxDPI = 8_000
    model.hasAutoPowerOff = true
    model.hasDebounce = true
  }

  static let md301Wired = MouseModel(
    "MD301Wired", "ProArt Mouse MD301 (Wired)", 0x1CD5,
    interface: 3, wireless: false, inherits: md301
  )

  static let pugio = MouseModel(
    "Pugio", "ROG Pugio", 0x1846,
    interface: 2, wireless: false
  ) { model in
    model.performanceLayout.pollingRate = .init(readOffset: 9, writeKey: 0x04)
    model.dpiCount = 2
    model.profileCount = 3
    model.minDPI = 50
    model.maxDPI = 7_200
    model.hasBattery = false
    model.hasLiftOff = true
    model.hasAngleSnapping = true
    model.hasRGB = true
    model.maxBrightness = 4
    model.lightingZones = [0, 1, 2]
    model.modes = [0, 1, 2, 3, 4, 5]
  }

  static let pugioII = MouseModel(
    "PugioII", "ROG Pugio II (Wireless)", 0x1908,
    interface: 0, wireless: true
  ) { model in
    model.profileCount = 3
    model.maxDPI = 16_000
    model.dpiStep = 100
    model.permitsDPISelection = false
    model.hasAutoPowerOff = true
    model.hasLowBatteryWarning = true
    model.batteryStep = 25
    model.batteryMax = 100
    model.hasLiftOff = true
    model.hasAngleSnapping = true
    model.hasDebounce = true
    model.hasRGB = true
    model.maxBrightness = 4
    model.lightingZones = [0, 1, 2]
  }

  static let pugioIIWired = MouseModel(
    "PugioIIWired", "ROG Pugio II (Wired)", 0x1906,
    interface: 0, wireless: false, inherits: pugioII
  )

  static let spathaX = MouseModel(
    "SpathaX", "ROG Spatha X (Wireless)", 0x1979,
    interface: 0, wireless: true
  ) { model in
    model.profileCount = 5
    model.maxDPI = 19_000
    model.hasDPIColors = true
    model.baseRates = [250, 500, 1000]
    model.hasAutoPowerOff = true
    model.hasLowBatteryWarning = true
    model.hasLiftOff = true
    model.hasAngleSnapping = true
    model.hasRGB = true
    model.lightingZones = [0, 1, 2]
  }

  static let spathaXWired = MouseModel(
    "SpathaXWired", "ROG Spatha X (Wired)", 0x1977,
    interface: 0, wireless: false, inherits: spathaX
  )

  static let strixCarry = MouseModel(
    "StrixCarry", "ROG Strix Carry (Wireless)", 0x18B4,
    interface: 1, wireless: true
  ) { model in
    model.performanceLayout = .short
    model.profileLayout = .init(profileOffset: 10, stageOffset: 11)
    model.dpiCount = 2
    model.profileCount = 3
    model.minDPI = 50
    model.maxDPI = 7_200
    model.permitsDPISelection = false
    model.hasAutoPowerOff = true
    model.hasLiftOff = true
    model.hasAngleSnapping = true
    model.hasDebounce = true
  }

  static let strixImpact = MouseModel(
    "StrixImpact", "Strix Impact", 0x1847,
    interface: 2, wireless: false
  ) { model in
    model.performanceLayout = .short
    model.dpiCount = 2
    model.maxDPI = 5_000
    model.hasBattery = false
    model.hasDebounce = true
    model.hasRGB = true
    model.maxBrightness = 4
    model.modes = [0, 1, 2, 4]
  }

  static let strixImpactII = MouseModel(
    "StrixImpactII", "ROG Strix Impact II", 0x18E1,
    interface: 0, wireless: false
  ) { model in
    model.profileCount = 3
    model.maxDPI = 6_200
    model.dpiStep = 100
    model.hasBattery = false
    model.hasAngleSnapping = true
    model.hasDebounce = true
    model.hasRGB = true
    model.maxBrightness = 4
    model.lightingZones = [0, 1, 2]
    model.modes = [0, 1, 2, 4]
  }

  static let strixImpactIIElectroPunk = MouseModel(
    "StrixImpactIIElectroPunk", "ROG Strix Impact II Electro Punk", 0x1956,
    interface: 0, wireless: false, inherits: strixImpactII
  )

  static let strixImpactIIMoonlightWhite = MouseModel(
    "StrixImpactIIMoonlightWhite", "ROG Strix Impact II Moonlight White", 0x19D2,
    interface: 0, wireless: false, inherits: strixImpactII
  )

  static let strixImpactIII = MouseModel(
    "StrixImpactIII", "ROG Strix Impact III", 0x1A88,
    interface: 0, wireless: false
  ) { model in
    model.profileCount = 3
    model.maxDPI = 12_000
    model.hasBattery = false
    model.hasAngleSnapping = true
    model.hasRGB = true
    model.lightingZones = [0, 1]
    model.modes = [0, 1, 2, 4, 0xF0]
  }

  static let strixImpactIIIWirelessOmni = MouseModel(
    "StrixImpactIIIWirelessOmni", "Strix Impact III Wireless (OMNI)", 0x1ACE,
    interface: 2, wireless: true, reportID: 0x03
  ) { model in
    model.profileCount = 5
    model.maxDPI = 36_000
    model.hasXYDPI = true
    model.hasDPIColors = true
    model.hasAutoPowerOff = true
    model.hasLowBatteryWarning = true
    model.hasLiftOff = true
    model.hasAngleSnapping = true
    model.hasAngleTuning = true
    model.angleStep = 5
    model.hasRGB = true
    model.lightingZones = [1]
    model.modes = [0, 1, 2, 4, 6, 0xF0]
    model.packetSize = 64
  }

  static let strixImpactIIWireless = MouseModel(
    "StrixImpactIIWireless", "ROG Strix Impact II (Wireless)", 0x1949,
    interface: 0, wireless: true
  ) { model in
    model.profileCount = 3
    model.maxDPI = 16_000
    model.dpiStep = 100
    model.permitsDPISelection = false
    model.hasAutoPowerOff = true
    model.hasLowBatteryWarning = true
    // The warning threshold is encoded in 25% units by this family.
    model.batteryStep = 25
    model.hasLiftOff = true
    model.hasAngleSnapping = true
    model.hasDebounce = true
    model.hasRGB = true
    model.maxBrightness = 4
    model.lightingZones = [0, 1]
    model.modes = [0, 1, 2, 4, 6, 0xF0]
  }

  static let strixImpactIIWirelessWired = MouseModel(
    "StrixImpactIIWirelessWired", "ROG Strix Impact II (Wired)", 0x1947,
    interface: 0, wireless: false, inherits: strixImpactIIWireless
  )

  static let tufM3 = MouseModel(
    "TUFM3", "TUF GAMING M3", 0x1910,
    interface: 1, wireless: false
  ) { model in
    model.maxDPI = 7_000
    model.dpiStep = 100
    model.hasBattery = false
    model.hasAngleSnapping = true
    model.hasDebounce = true
    model.hasRGB = true
    model.maxBrightness = 4
    model.modes = [0, 1, 2, 4]
  }

  static let tufM3GenII = MouseModel(
    "TUFM3GenII", "TUF GAMING M3 (Gen II)", 0x1A9B,
    interface: 2, wireless: false, inherits: tufM3
  ) { model in
    model.profileLayout.stageNumbering = .zeroBased
    model.maxDPI = 8_000
    model.dpiStep = 50
    model.hasDPIColors = true
    model.maxBrightness = 100
  }

  static let tufM4Air = MouseModel(
    "TUFM4Air", "TUF GAMING M4 Air", 0x1A03,
    interface: 0, wireless: false
  ) { model in
    model.profileCount = 3
    model.maxDPI = 16_000
    model.dpiStep = 100
    model.hasBattery = false
    model.hasLiftOff = true
    model.hasAngleSnapping = true
  }

  static let tufM4Wirelss = MouseModel(
    "TUFM4Wirelss", "TUF GAMING M4 (Wireless)", 0x19F4,
    interface: 0, wireless: true
  ) { model in
    model.profileCount = 3
    model.maxDPI = 12_000
    model.dpiStep = 100
    model.hasAutoPowerOff = true
    model.hasLowBatteryWarning = true
    model.hasAngleSnapping = true
    model.hasDebounce = true
  }

  static let tufM4WirelssCN = MouseModel(
    "TUFM4WirelssCN", "TX GAMING MOUSE (Wireless)", 0x1A8D,
    interface: 0, wireless: true, inherits: tufM4Wirelss
  )

  static let txGamingMini = MouseModel(
    "TXGamingMini", "TX GAMING MOUSE Mini (Wireless)", 0x1AF5,
    interface: 0, wireless: true, inherits: tufM4Wirelss
  ) { model in
    model.dpiStep = 50
    model.hasXYDPI = true
  }

  static let txGamingMiniWired = MouseModel(
    "TXGamingMiniWired", "TX GAMING MOUSE Mini (Wired)", 0x1AF3,
    interface: 0, wireless: false, inherits: txGamingMini
  )

  static let tufGamingMiniMiku = MouseModel(
    "TUFGamingMiniMiku", "TUF GAMING Mini Miku Edition (Wireless)", 0x1C57,
    interface: 0, wireless: true, inherits: txGamingMini
  ) { model in
    model.hasRGB = true
  }

  static let tufGamingMiniMikuWired = MouseModel(
    "TUFGamingMiniMikuWired", "TUF GAMING Mini Miku Edition (Wired)", 0x1C56,
    interface: 0, wireless: false, inherits: tufGamingMiniMiku
  )

  static let tufM5 = MouseModel(
    "TUFM5", "TUF GAMING M5", 0x1898,
    interface: 2, wireless: false
  ) { model in
    model.performanceLayout = .short
    model.dpiCount = 2
    model.profileCount = 3
    model.maxDPI = 6_200
    model.dpiStep = 100
    model.hasBattery = false
    model.hasAngleSnapping = true
    model.hasDebounce = true
    model.hasRGB = true
    model.maxBrightness = 4
    model.modes = [0, 1, 2, 4]
  }
}
