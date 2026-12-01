package com.iotplatform.iot_app

import android.Manifest
import android.bluetooth.BluetoothManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.ScanResult
import android.net.wifi.WifiInfo
import android.net.wifi.WifiManager
import android.net.wifi.WifiNetworkSpecifier
import android.nfc.NdefMessage
import android.nfc.NdefRecord
import android.nfc.NfcAdapter
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.net.Inet4Address
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL_NAME = "com.iotplatform.iot_app/wifi_native"
        private const val MIN_ACTIVE_SCAN_INTERVAL_MS = 16_000L
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var lastActiveScanWallMs: Long = 0L
    private var boundHotspotNetwork: Network? = null
    private var boundHotspotCallback: ConnectivityManager.NetworkCallback? = null
    private var multicastLock: WifiManager.MulticastLock? = null
    private var activeScanReceiver: BroadcastReceiver? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
            .setMethodCallHandler { call, result ->
                handleMethodCall(call, result)
            }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    override fun onDestroy() {
        cleanupHotspotBinding()
        releaseMulticastLockInternal()
        unregisterActiveScanReceiver()
        super.onDestroy()
    }

    private fun extractNdefPayloadFromIntent(sourceIntent: Intent?): String? {
        if (sourceIntent == null || sourceIntent.action != NfcAdapter.ACTION_NDEF_DISCOVERED) {
            return null
        }
        val rawMessages = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            sourceIntent.getParcelableArrayExtra(
                NfcAdapter.EXTRA_NDEF_MESSAGES,
                NdefMessage::class.java
            )?.toList()
        } else {
            @Suppress("DEPRECATION")
            sourceIntent.getParcelableArrayExtra(NfcAdapter.EXTRA_NDEF_MESSAGES)
                ?.mapNotNull { it as? NdefMessage }
        } ?: return null

        for (msg in rawMessages) {
            for (rec in msg.records) {
                val payload = rec.payload ?: continue
                if (payload.isEmpty()) continue
                if (rec.tnf == NdefRecord.TNF_WELL_KNOWN && rec.type.contentEquals(NdefRecord.RTD_URI)) {
                    val uri = rec.toUri()?.toString()
                    if (!uri.isNullOrBlank()) return uri
                }
                if (rec.tnf == NdefRecord.TNF_WELL_KNOWN && rec.type.contentEquals(NdefRecord.RTD_TEXT)) {
                    val langLen = payload[0].toInt() and 0x3F
                    if (payload.size > 1 + langLen) {
                        return String(payload, 1 + langLen, payload.size - 1 - langLen, Charsets.UTF_8)
                    }
                }
                return String(payload, Charsets.UTF_8)
            }
        }
        return null
    }

    private fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getEnvironment" -> result.success(getEnvironmentMap())
            "consumePendingNfcPayload" -> {
                val extracted = extractNdefPayloadFromIntent(intent)
                if (extracted != null) {
                    intent?.action = Intent.ACTION_MAIN
                }
                result.success(mapOf("payload" to extracted))
            }
            "scanNetworks" -> {
                val forceRefresh = call.argument<Boolean>("forceRefresh") ?: false
                scanWifiNetworks(forceRefresh, result)
            }
            "connectToHotspot" -> {
                val ssid = call.argument<String>("ssid")?.trim().orEmpty()
                val password = call.argument<String>("password")
                val isOpen = call.argument<Boolean>("isOpen") ?: password.isNullOrEmpty()
                val timeoutMs = call.argument<Int>("timeoutMs") ?: 35_000
                connectToHotspot(ssid, password, isOpen, timeoutMs, result)
            }
            "disconnectHotspot" -> {
                cleanupHotspotBinding()
                result.success(mapOf("disconnected" to true))
            }
            "acquireMulticastLock" -> {
                val acquired = acquireMulticastLockInternal()
                result.success(mapOf("acquired" to acquired))
            }
            "releaseMulticastLock" -> {
                releaseMulticastLockInternal()
                result.success(mapOf("released" to true))
            }
            "openSystemSettings" -> {
                val target = call.argument<String>("target") ?: "wifi"
                openSystemSettingsScreen(target)
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun wifiManager(): WifiManager =
        applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager

    private fun connectivityManager(): ConnectivityManager =
        applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager

    private fun isLocationServiceEnabled(): Boolean {
        val lm = applicationContext.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
            ?: return false
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            lm.isLocationEnabled
        } else {
            @Suppress("DEPRECATION")
            val mode = Settings.Secure.getInt(
                contentResolver,
                Settings.Secure.LOCATION_MODE,
                Settings.Secure.LOCATION_MODE_OFF
            )
            mode != Settings.Secure.LOCATION_MODE_OFF
        }
    }

    private fun isBluetoothEnabled(): Boolean {
        val bm = applicationContext.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        return bm?.adapter?.isEnabled == true
    }

    private fun hasPermission(perm: String): Boolean =
        ContextCompat.checkSelfPermission(this, perm) == PackageManager.PERMISSION_GRANTED

    private fun cleanSsid(raw: String?): String? {
        if (raw.isNullOrBlank()) return null
        val trimmed = raw.trim().removeSurrounding("\"")
        if (trimmed.isEmpty() ||
            trimmed.equals("<unknown ssid>", ignoreCase = true) ||
            trimmed == "0x"
        ) {
            return null
        }
        return trimmed
    }

    private fun cleanBssid(raw: String?): String? {
        if (raw.isNullOrBlank()) return null
        val trimmed = raw.trim().uppercase()
        if (trimmed == "02:00:00:00:00:00" || trimmed == "00:00:00:00:00:00") {
            return null
        }
        return trimmed
    }

    @Suppress("DEPRECATION")
    private fun currentWifiDetails(): Map<String, Any?> {
        val wm = wifiManager()
        val cm = connectivityManager()
        var wifiInfo: WifiInfo? = null

        val activeNet = cm.activeNetwork
        if (activeNet != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val caps = cm.getNetworkCapabilities(activeNet)
            val transportInfo = caps?.transportInfo
            if (transportInfo is WifiInfo) {
                wifiInfo = transportInfo
            }
        }
        if (wifiInfo == null) {
            wifiInfo = wm.connectionInfo
        }

        val ssid = cleanSsid(wifiInfo?.ssid)
        val bssid = cleanBssid(wifiInfo?.bssid)
        val rssi = wifiInfo?.rssi?.takeIf { it in -126..-1 }
        val freq = wifiInfo?.frequency?.takeIf { it > 0 }

        var ipv4: String? = null
        if (activeNet != null) {
            val lp = cm.getLinkProperties(activeNet)
            ipv4 = lp?.linkAddresses
                ?.mapNotNull { it.address as? Inet4Address }
                ?.firstOrNull { !it.isLoopbackAddress }
                ?.hostAddress
        }

        return mapOf(
            "currentSsid" to ssid,
            "currentBssid" to bssid,
            "currentRssi" to rssi,
            "currentFrequencyMhz" to freq,
            "currentIpv4" to ipv4
        )
    }

    private fun getEnvironmentMap(): Map<String, Any?> {
        val wm = wifiManager()
        val fineGranted = hasPermission(Manifest.permission.ACCESS_FINE_LOCATION)
        val coarseGranted = hasPermission(Manifest.permission.ACCESS_COARSE_LOCATION)
        val nearbyWifiGranted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            hasPermission(Manifest.permission.NEARBY_WIFI_DEVICES)
        } else {
            true
        }
        val bleScanGranted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            hasPermission(Manifest.permission.BLUETOOTH_SCAN) &&
                hasPermission(Manifest.permission.BLUETOOTH_CONNECT)
        } else {
            fineGranted
        }

        val current = currentWifiDetails()
        return mapOf(
            "platform" to "android",
            "sdkInt" to Build.VERSION.SDK_INT,
            "scanSupported" to true,
            "wifiEnabled" to wm.isWifiEnabled,
            "bluetoothEnabled" to isBluetoothEnabled(),
            "locationServiceEnabled" to isLocationServiceEnabled(),
            "hasFineLocationPermission" to fineGranted,
            "hasCoarseLocationPermission" to coarseGranted,
            "hasNearbyWifiPermission" to nearbyWifiGranted,
            "hasBluetoothPermissions" to bleScanGranted,
            "hotspotBound" to (boundHotspotNetwork != null),
            "currentSsid" to current["currentSsid"],
            "currentBssid" to current["currentBssid"],
            "currentRssi" to current["currentRssi"],
            "currentFrequencyMhz" to current["currentFrequencyMhz"],
            "currentIpv4" to current["currentIpv4"]
        )
    }

    private fun classifySecurity(capabilities: String?): String {
        val caps = capabilities?.uppercase().orEmpty()
        return when {
            caps.contains("EAP") -> "enterprise"
            caps.contains("SAE") || caps.contains("WPA3") -> "wpa3"
            caps.contains("WPA2") || caps.contains("RSN") || caps.contains("WPA") || caps.contains("PSK") -> "wpa2"
            caps.contains("WEP") -> "wep"
            caps.contains("OWE") -> "open"
            else -> "open"
        }
    }

    private fun readCachedScanMaps(connectedSsid: String?, connectedBssid: String?): List<Map<String, Any?>> {
        val rawResults: List<ScanResult> = try {
            wifiManager().scanResults ?: emptyList()
        } catch (_: SecurityException) {
            emptyList()
        }

        val nowElapsedUs = SystemClock.elapsedRealtimeNanos() / 1_000L
        data class AggregatedEntry(
            val ssid: String,
            val securityType: String,
            val isProtected: Boolean,
            var bestBssid: String?,
            var bestRssi: Int,
            var bestFreqMhz: Int,
            var has24Ghz: Boolean,
            var has5Ghz: Boolean,
            var freshestAgeMs: Long,
            val bssids: MutableSet<String>
        )

        val grouped = LinkedHashMap<String, AggregatedEntry>()
        for (sr in rawResults) {
            @Suppress("DEPRECATION")
            val rawSsid = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                sr.wifiSsid?.toString() ?: sr.SSID
            } else {
                sr.SSID
            }
            val ssid = cleanSsid(rawSsid) ?: continue
            val secType = classifySecurity(sr.capabilities)
            val isProtected = secType != "open"
            val securityFamily = if (isProtected) "protected" else "open"
            val key = "$ssid|$securityFamily"
            val bssid = cleanBssid(sr.BSSID)
            val freq = sr.frequency
            val is24 = freq in 2400..2500
            val is5 = freq in 4900..5900
            val ageMs = ((nowElapsedUs - sr.timestamp).coerceAtLeast(0L)) / 1_000L

            val existing = grouped[key]
            if (existing == null) {
                val set = LinkedHashSet<String>()
                if (bssid != null) set.add(bssid)
                grouped[key] = AggregatedEntry(
                    ssid = ssid,
                    securityType = secType,
                    isProtected = isProtected,
                    bestBssid = bssid,
                    bestRssi = sr.level,
                    bestFreqMhz = freq,
                    has24Ghz = is24,
                    has5Ghz = is5,
                    freshestAgeMs = ageMs,
                    bssids = set
                )
            } else {
                if (bssid != null) existing.bssids.add(bssid)
                existing.has24Ghz = existing.has24Ghz || is24
                existing.has5Ghz = existing.has5Ghz || is5
                if (ageMs < existing.freshestAgeMs) existing.freshestAgeMs = ageMs
                // Preferir AP de 2.4 GHz cuando la señal es razonable (dispositivos IoT usan 2.4 GHz)
                val preferThis = (is24 && ! (existing.bestFreqMhz in 2400..2500) && sr.level > -82) ||
                    (sr.level > existing.bestRssi)
                if (preferThis) {
                    existing.bestRssi = sr.level
                    existing.bestBssid = bssid ?: existing.bestBssid
                    existing.bestFreqMhz = freq
                }
            }
        }

        val sorted = grouped.values.sortedWith(
            compareByDescending<AggregatedEntry> { entry ->
                (connectedSsid != null && entry.ssid == connectedSsid) ||
                    (connectedBssid != null && entry.bssids.contains(connectedBssid))
            }.thenByDescending { it.bestRssi }
        )

        return sorted.map { entry ->
            val isConn = (connectedSsid != null && entry.ssid == connectedSsid) ||
                (connectedBssid != null && entry.bssids.contains(connectedBssid))
            mapOf(
                "ssid" to entry.ssid,
                "bssid" to entry.bestBssid,
                "bssids" to entry.bssids.toList(),
                "rssi" to entry.bestRssi,
                "frequencyMhz" to entry.bestFreqMhz,
                "securityType" to entry.securityType,
                "isProtected" to entry.isProtected,
                "is24Ghz" to entry.has24Ghz,
                "is5Ghz" to entry.has5Ghz,
                "isConnected" to isConn,
                "ageMs" to entry.freshestAgeMs
            )
        }
    }

    private fun unregisterActiveScanReceiver() {
        val rx = activeScanReceiver ?: return
        activeScanReceiver = null
        try {
            applicationContext.unregisterReceiver(rx)
        } catch (_: Exception) {
        }
    }

    @Suppress("DEPRECATION")
    private fun scanWifiNetworks(forceRefresh: Boolean, result: MethodChannel.Result) {
        val wm = wifiManager()
        val env = getEnvironmentMap()
        val connectedSsid = env["currentSsid"] as? String
        val connectedBssid = env["currentBssid"] as? String

        if (!wm.isWifiEnabled) {
            result.success(
                mapOf(
                    "wifiEnabled" to false,
                    "locationServiceEnabled" to isLocationServiceEnabled(),
                    "permissionGranted" to (env["hasFineLocationPermission"] == true),
                    "throttled" to false,
                    "fromCache" to false,
                    "networks" to emptyList<Map<String, Any?>>()
                )
            )
            return
        }

        val fineGranted = env["hasFineLocationPermission"] == true
        if (!fineGranted || !isLocationServiceEnabled()) {
            result.success(
                mapOf(
                    "wifiEnabled" to true,
                    "locationServiceEnabled" to isLocationServiceEnabled(),
                    "permissionGranted" to fineGranted,
                    "throttled" to false,
                    "fromCache" to true,
                    "networks" to emptyList<Map<String, Any?>>()
                )
            )
            return
        }

        val nowWall = System.currentTimeMillis()
        val cachedNow = readCachedScanMaps(connectedSsid, connectedBssid)
        if (!forceRefresh && cachedNow.isNotEmpty() && (nowWall - lastActiveScanWallMs) < MIN_ACTIVE_SCAN_INTERVAL_MS) {
            result.success(
                mapOf(
                    "wifiEnabled" to true,
                    "locationServiceEnabled" to true,
                    "permissionGranted" to true,
                    "throttled" to false,
                    "fromCache" to true,
                    "networks" to cachedNow
                )
            )
            return
        }

        val completed = AtomicBoolean(false)
        unregisterActiveScanReceiver()

        val finishScan = { updated: Boolean, throttled: Boolean ->
            if (completed.compareAndSet(false, true)) {
                unregisterActiveScanReceiver()
                val freshEnv = currentWifiDetails()
                val list = readCachedScanMaps(
                    freshEnv["currentSsid"] as? String ?: connectedSsid,
                    freshEnv["currentBssid"] as? String ?: connectedBssid
                )
                result.success(
                    mapOf(
                        "wifiEnabled" to wm.isWifiEnabled,
                        "locationServiceEnabled" to isLocationServiceEnabled(),
                        "permissionGranted" to true,
                        "throttled" to throttled,
                        "fromCache" to !updated,
                        "networks" to list
                    )
                )
            }
        }

        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                val success = intent?.getBooleanExtra(WifiManager.EXTRA_RESULTS_UPDATED, false) ?: false
                mainHandler.post { finishScan(success, !success) }
            }
        }
        activeScanReceiver = receiver

        val filter = IntentFilter(WifiManager.SCAN_RESULTS_AVAILABLE_ACTION)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            applicationContext.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            applicationContext.registerReceiver(receiver, filter)
        }

        lastActiveScanWallMs = nowWall
        val started = try {
            wm.startScan()
        } catch (_: Exception) {
            false
        }

        if (!started) {
            // Android aplicó throttling de escaneo -> devolver caché real sin bloquear
            finishScan(false, true)
            return
        }

        mainHandler.postDelayed({ finishScan(false, false) }, 3_500L)
    }

    private fun connectToHotspot(
        ssid: String,
        password: String?,
        isOpen: Boolean,
        timeoutMs: Int,
        result: MethodChannel.Result
    ) {
        if (ssid.isEmpty()) {
            result.success(mapOf("connected" to false, "reason" to "empty_ssid"))
            return
        }

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            result.success(mapOf("connected" to false, "legacyFallback" to true))
            return
        }

        cleanupHotspotBinding()
        val cm = connectivityManager()
        val responded = AtomicBoolean(false)

        val specBuilder = WifiNetworkSpecifier.Builder().setSsid(ssid)
        if (!isOpen && !password.isNullOrEmpty()) {
            if (password.length < 8) {
                result.success(mapOf("connected" to false, "reason" to "invalid_passphrase_length"))
                return
            }
            specBuilder.setWpa2Passphrase(password)
        }

        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .setNetworkSpecifier(specBuilder.build())
            .build()

        val callback = object : ConnectivityManager.NetworkCallback() {
            private fun completeWithLinkProperties(network: Network, bound: Boolean, lp: LinkProperties?) {
                if (!responded.compareAndSet(false, true)) return
                val (localIp, gatewayIp) = extractIpv4AndGateway(lp)
                mainHandler.post {
                    result.success(
                        mapOf(
                            "connected" to true,
                            "bound" to bound,
                            "ssid" to ssid,
                            "localIp" to localIp,
                            "gatewayIp" to gatewayIp
                        )
                    )
                }
            }

            override fun onAvailable(network: Network) {
                val bound = cm.bindProcessToNetwork(network)
                boundHotspotNetwork = network
                val lp = cm.getLinkProperties(network)
                val (localIp, _) = extractIpv4AndGateway(lp)
                if (localIp != null) {
                    completeWithLinkProperties(network, bound, lp)
                } else {
                    // Wait briefly for DHCP IPv4 + route assignment (`onLinkPropertiesChanged`),
                    // falling back after 1800 ms so the call never hangs if LinkProperties lags.
                    mainHandler.postDelayed({
                        if (!responded.get() && boundHotspotNetwork == network) {
                            val reBound = cm.bindProcessToNetwork(network)
                            completeWithLinkProperties(network, reBound, cm.getLinkProperties(network))
                        }
                    }, 1_800L)
                }
            }

            override fun onLinkPropertiesChanged(network: Network, linkProperties: LinkProperties) {
                if (boundHotspotNetwork == network && !responded.get()) {
                    val (localIp, _) = extractIpv4AndGateway(linkProperties)
                    if (localIp != null) {
                        val bound = cm.bindProcessToNetwork(network)
                        completeWithLinkProperties(network, bound, linkProperties)
                    }
                }
            }

            override fun onUnavailable() {
                if (boundHotspotCallback === this) {
                    boundHotspotCallback = null
                    boundHotspotNetwork = null
                }
                if (responded.compareAndSet(false, true)) {
                    mainHandler.post {
                        result.success(
                            mapOf(
                                "connected" to false,
                                "reason" to "unavailable_or_cancelled"
                            )
                        )
                    }
                }
            }

            override fun onLost(network: Network) {
                if (boundHotspotNetwork == network) {
                    cm.bindProcessToNetwork(null)
                    boundHotspotNetwork = null
                }
            }
        }

        boundHotspotCallback = callback
        try {
            cm.requestNetwork(request, callback, timeoutMs.coerceIn(5_000, 45_000))
        } catch (e: Exception) {
            boundHotspotCallback = null
            if (responded.compareAndSet(false, true)) {
                result.success(
                    mapOf(
                        "connected" to false,
                        "reason" to (e.message ?: "request_network_failed")
                    )
                )
            }
        }
    }

    private fun extractIpv4AndGateway(lp: LinkProperties?): Pair<String?, String?> {
        if (lp == null) return Pair(null, null)
        val localIp = lp.linkAddresses
            .mapNotNull { it.address as? Inet4Address }
            .firstOrNull { !it.isLoopbackAddress && !it.isAnyLocalAddress }
            ?.hostAddress
        val routeGateway = lp.routes
            .mapNotNull { it.gateway as? Inet4Address }
            .firstOrNull { !it.isLoopbackAddress && !it.isAnyLocalAddress && it.hostAddress != "0.0.0.0" }
            ?.hostAddress
        val inferredGateway = routeGateway ?: localIp?.let { ip ->
            val parts = ip.split('.')
            if (parts.size == 4) "${parts[0]}.${parts[1]}.${parts[2]}.1" else null
        }
        return Pair(localIp, inferredGateway)
    }

    private fun cleanupHotspotBinding() {
        val cm = connectivityManager()
        try {
            cm.bindProcessToNetwork(null)
        } catch (_: Exception) {
        }
        val cb = boundHotspotCallback
        boundHotspotCallback = null
        boundHotspotNetwork = null
        if (cb != null) {
            try {
                cm.unregisterNetworkCallback(cb)
            } catch (_: Exception) {
            }
        }
    }

    private fun acquireMulticastLockInternal(): Boolean {
        return try {
            var lock = multicastLock
            if (lock == null) {
                lock = wifiManager().createMulticastLock("iot_app_provisioning_multicast").apply {
                    setReferenceCounted(false)
                }
                multicastLock = lock
            }
            if (!lock.isHeld) {
                lock.acquire()
            }
            lock.isHeld
        } catch (_: Exception) {
            false
        }
    }

    private fun releaseMulticastLockInternal() {
        try {
            multicastLock?.let {
                if (it.isHeld) it.release()
            }
        } catch (_: Exception) {
        }
    }

    private fun openSystemSettingsScreen(target: String) {
        val action = when (target.lowercase()) {
            "bluetooth" -> Settings.ACTION_BLUETOOTH_SETTINGS
            "location" -> Settings.ACTION_LOCATION_SOURCE_SETTINGS
            else -> Settings.ACTION_WIFI_SETTINGS
        }
        try {
            val intent = Intent(action).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
        } catch (_: Exception) {
        }
    }
}
