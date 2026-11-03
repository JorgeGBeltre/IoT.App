/// Strongly-typed asset paths (`69` PNG/GIF graphics + `1` TTF font) bundled
/// with `IoT.App`.
final class AppAssets {
  const AppAssets._();

  // Add Device & Pairing Wizard
  static const String fastPairBg = 'assets/images/add_device/fast_pair_bg.png';
  static const String fastPairIcon =
      'assets/images/add_device/fast_pair_icon.png';
  static const String fastPairArrow =
      'assets/images/add_device/fast_pair_arrow.png';
  static const String scanQrIcon = 'assets/images/add_device/scan_qr_icon.png';
  static const String blePairIcon =
      'assets/images/add_device/ble_pair_icon.png';
  static const String apPairIcon = 'assets/images/add_device/ap_pair_icon.png';
  static const String apModeArrow =
      'assets/images/add_device/ap_mode_arrow.png';
  static const String voicePairIcon =
      'assets/images/add_device/voice_pair_icon.png';
  static const String matterLogo = 'assets/images/add_device/matter_logo.png';
  static const String addMatterDevice =
      'assets/images/add_device/add_matter_device.png';
  static const String nfcLogo = 'assets/images/add_device/nfc_logo.png';
  static const String nfcLogoDark =
      'assets/images/add_device/nfc_logo_dark.png';
  static const String switchCategory =
      'assets/images/add_device/switch_category.png';
  static const String socketCategory =
      'assets/images/add_device/socket_category.png';
  static const String wifiBannerLight =
      'assets/images/add_device/wifi_banner_light.png';
  static const String wifiBannerDark =
      'assets/images/add_device/wifi_banner_dark.png';
  static const String wifiInputIcon =
      'assets/images/add_device/wifi_input_icon.png';
  static const String pwdInputIcon =
      'assets/images/add_device/pwd_input_icon.png';
  static const String pwdVisibleIcon =
      'assets/images/add_device/pwd_visible_icon.png';
  static const String pwdInvisibleIcon =
      'assets/images/add_device/pwd_invisible_icon.png';
  static const String switchWifiIcon =
      'assets/images/add_device/switch_wifi_icon.png';
  static const String apConnectHotspotGif =
      'assets/images/add_device/ap_connect_hotspot.gif';
  static const String bleGuidance =
      'assets/images/add_device/ble_guidance.png';
  static const String voiceGuidance =
      'assets/images/add_device/voice_guidance.png';
  static const String fastPairError =
      'assets/images/add_device/fast_pair_error.png';
  static const String pairSuccess =
      'assets/images/add_device/pair_success.png';
  static const String flashOn = 'assets/images/add_device/flash_on.png';
  static const String flashOff = 'assets/images/add_device/flash_off.png';
  static const String normalIntroduce =
      'assets/images/add_device/normal_introduce.png';
  static const String manualPairIcon =
      'assets/images/add_device/manual_pair_icon.png';
  static const String manualPairGuidance =
      'assets/images/add_device/manual_pair_guidance.png';
  static const String icRename = 'assets/images/add_device/ic_rename.png';

  // Category Catalog (`js_bussiness_adddevice_image_alldevicemode_deviceicon_*`)
  static const String catBreaker = 'assets/images/categories/breaker.png';
  static const String catAmmeter = 'assets/images/categories/ammeter.png';
  static const String catBulb = 'assets/images/categories/bulb.png';
  static const String catLightStrip =
      'assets/images/categories/light_strip.png';
  static const String catRfBridge = 'assets/images/categories/rf_bridge.png';
  static const String catZigbee = 'assets/images/categories/zigbee.png';
  static const String catCurtain = 'assets/images/categories/curtain.png';
  static const String catSmartFan = 'assets/images/categories/smart_fan.png';

  // FusePair Radar & Discovered Transports (`...fusepairmode_image_*`)
  static const String fuseScanInit = 'assets/images/fuse_pair/scan_init.png';
  static const String fuseScanning = 'assets/images/fuse_pair/scanning.png';
  static const String fuseScanned = 'assets/images/fuse_pair/scanned.png';
  static const String fuseScanFailed =
      'assets/images/fuse_pair/scan_failed.png';
  static const String fuseBleDevice = 'assets/images/fuse_pair/ble_device.png';
  static const String fuseEspDevice = 'assets/images/fuse_pair/esp_device.png';
  static const String fuseMdnsDevice =
      'assets/images/fuse_pair/mdns_device.png';
  static const String fuseMatterDevice =
      'assets/images/fuse_pair/matter_device.png';
  static const String guideSuccess =
      'assets/images/fuse_pair/guide_success.png';
  static const String guideFailed = 'assets/images/fuse_pair/guide_failed.png';
  static const String warnBadge = 'assets/images/fuse_pair/warn.png';

  // Device Settings, Power-on State, LAN Monitor & Firmware OTA
  static const String deviceSettingLan =
      'assets/images/settings/device_setting_lan.png';
  static const String isSelectCheck = 'assets/images/settings/is_select.png';
  static const String startupSwitchOn =
      'assets/images/settings/startup_switch_on.png';
  static const String startupSwitchOff =
      'assets/images/settings/startup_switch_off.png';
  static const String otaUpgradable =
      'assets/images/settings/ota_upgradable.png';
  static const String otaSuccess = 'assets/images/settings/ota_success.png';

  // App Shell (`Scene`, `Message`, `Search`)
  static const String messageEmpty = 'assets/images/shell/message_empty.png';
  static const String searchEmpty = 'assets/images/shell/search_empty.png';
  static const String sceneLogLight = 'assets/images/shell/scene_log_light.png';
  static const String sceneLogDark = 'assets/images/shell/scene_log_dark.png';

  // UIID 32 Power-Monitoring Switch (`PSC-B67-GL`) & Common Switch Controls
  static const String uiid32DetailOn = 'assets/images/uiid32/detail_on.png';
  static const String uiid32DetailOff = 'assets/images/uiid32/detail_off.png';
  static const String uiid32ListOnline = 'assets/images/uiid32/list_online.png';
  static const String uiid32ListOffline =
      'assets/images/uiid32/list_offline.png';
  static const String uiid32PowerStats = 'assets/images/uiid32/power_stats.png';
  static const String uiid32Cycle = 'assets/images/uiid32/cycle.png';
  static const String switchBtnOn = 'assets/images/uiid32/switch_btn_on.png';
  static const String switchBtnOff = 'assets/images/uiid32/switch_btn_off.png';
}
