package com.midterm.shooboosha

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.BluetoothSocket
import android.bluetooth.BluetoothStatusCodes
import android.bluetooth.le.BluetoothLeScanner
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.location.LocationManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

class Hc06BluetoothPlugin :
    FlutterPlugin,
    ActivityAware,
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler,
    PluginRegistry.RequestPermissionsResultListener,
    PluginRegistry.ActivityResultListener {

    companion object {
        private const val TAG = "Hc06Bluetooth"
        private const val METHOD_CHANNEL = "com.midterm.shooboosha/bluetooth"
        private const val EVENT_CHANNEL = "com.midterm.shooboosha/bluetooth_events"
        private const val REQ_PERMISSIONS = 4601
        private const val REQ_ENABLE_BT = 4602
        private const val BLE_SCAN_DURATION_MS = 12_000L
        private const val BLE_CONNECT_TIMEOUT_MS = 10_000L
        private const val BLE_WRITE_TIMEOUT_MS = 1_500L
        private const val BLE_CHUNK_SIZE = 20

        private val SPP_UUID: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
        private val CCCD_UUID: UUID = UUID.fromString("00002902-0000-1000-8000-00805F9B34FB")

        // Common BLE UART services (HM-10 / HC-06 BLE / AT-09 / JDY-08 / JDY-23 / BT05 / NUS / FFF0 / ISSC)
        private val UUID_FFE0: UUID = UUID.fromString("0000ffe0-0000-1000-8000-00805f9b34fb")
        private val UUID_FFE1: UUID = UUID.fromString("0000ffe1-0000-1000-8000-00805f9b34fb")
        private val UUID_FFE2: UUID = UUID.fromString("0000ffe2-0000-1000-8000-00805f9b34fb")
        private val UUID_NUS_SVC: UUID = UUID.fromString("6e400001-b5a3-f393-e0a9-e50e24dcca9e")
        private val UUID_NUS_TX: UUID = UUID.fromString("6e400002-b5a3-f393-e0a9-e50e24dcca9e")
        private val UUID_NUS_RX: UUID = UUID.fromString("6e400003-b5a3-f393-e0a9-e50e24dcca9e")
        private val UUID_FFF0: UUID = UUID.fromString("0000fff0-0000-1000-8000-00805f9b34fb")
        private val UUID_ISSC_SVC: UUID = UUID.fromString("49535343-fe7d-4ae5-8fa9-9fafd205e455")

        private val STANDARD_NON_UART_SERVICES: Set<String> = setOf(
            "00001800-0000-1000-8000-00805f9b34fb", // Generic Access
            "00001801-0000-1000-8000-00805f9b34fb", // Generic Attribute
            "0000180a-0000-1000-8000-00805f9b34fb", // Device Information
            "0000180f-0000-1000-8000-00805f9b34fb"  // Battery Service
        )
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val connectExecutor = Executors.newSingleThreadExecutor()
    private val writeExecutor = Executors.newSingleThreadExecutor()
    private val connectGeneration = AtomicInteger(0)

    private val discoveredDeviceTypes = ConcurrentHashMap<String, Int>()
    private val discoveredDeviceNames = ConcurrentHashMap<String, String>()
    private val leSeenAddresses = ConcurrentHashMap.newKeySet<String>()

    private var appContext: Context? = null
    private var activity: Activity? = null
    private var activityBinding: ActivityPluginBinding? = null

    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null

    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    private var receiverRegistered = false
    private var pendingPermissionCallback: ((Boolean) -> Unit)? = null
    private var pendingPermissionForScan: Boolean = false
    private var pendingEnableCallback: ((Boolean) -> Unit)? = null

    @Volatile
    private var isLeScanning = false
    private val stopLeScanRunnable = Runnable {
        stopBleScanInternal(emitScanDoneIfClassicIdle = true)
    }

    private val socketLock = Any()

    // Classic RFCOMM state
    @Volatile
    private var connectingSocket: BluetoothSocket? = null

    @Volatile
    private var connectedSocket: BluetoothSocket? = null

    @Volatile
    private var connectedInput: InputStream? = null

    @Volatile
    private var connectedOutput: OutputStream? = null

    // BLE GATT UART state
    @Volatile
    private var connectingGatt: BluetoothGatt? = null

    @Volatile
    private var connectedGatt: BluetoothGatt? = null

    @Volatile
    private var bleTxCharacteristic: BluetoothGattCharacteristic? = null

    @Volatile
    private var bleRxCharacteristic: BluetoothGattCharacteristic? = null

    @Volatile
    private var bleWriteLatch: CountDownLatch? = null

    @Volatile
    private var bleWriteStatus: Int = BluetoothGatt.GATT_SUCCESS

    @Volatile
    private var bleDescriptorLatch: CountDownLatch? = null

    @Volatile
    private var connectedAddress: String? = null

    @Volatile
    private var intentionalDisconnect = false

    private var readerThread: Thread? = null

    private val leScanCallback = object : ScanCallback() {
        @SuppressLint("MissingPermission")
        override fun onScanResult(callbackType: Int, result: ScanResult?) {
            val device = result?.device ?: return
            val addr = device.address?.trim()?.uppercase() ?: return
            if (addr.isEmpty()) return

            leSeenAddresses.add(addr)
            val existingType = discoveredDeviceTypes[addr]
            if (existingType == null || existingType == BluetoothDevice.DEVICE_TYPE_UNKNOWN) {
                val reportedType = safeDeviceType(device)
                discoveredDeviceTypes[addr] =
                    if (reportedType != BluetoothDevice.DEVICE_TYPE_UNKNOWN) {
                        reportedType
                    } else {
                        BluetoothDevice.DEVICE_TYPE_LE
                    }
            }

            val advName = result.scanRecord?.deviceName?.trim().orEmpty()
            val resolvedName = advName.ifEmpty {
                safeDeviceName(device).ifEmpty { discoveredDeviceNames[addr].orEmpty() }
            }
            if (resolvedName.isNotEmpty()) {
                discoveredDeviceNames[addr] = resolvedName
            }

            emitEvent(
                mapOf(
                    "type" to "deviceFound",
                    "name" to resolvedName,
                    "address" to addr,
                    "isBonded" to (safeBondState(device) == BluetoothDevice.BOND_BONDED),
                    "rssi" to result.rssi
                )
            )
        }

        override fun onBatchScanResults(results: MutableList<ScanResult>?) {
            results?.forEach { onScanResult(ScanSettings.CALLBACK_TYPE_ALL_MATCHES, it) }
        }

        override fun onScanFailed(errorCode: Int) {
            Log.w(TAG, "BLE scan failed with errorCode=$errorCode")
            isLeScanning = false
        }
    }

    private val bluetoothReceiver = object : BroadcastReceiver() {
        @SuppressLint("MissingPermission")
        override fun onReceive(context: Context?, intent: Intent?) {
            val action = intent?.action ?: return
            when (action) {
                BluetoothDevice.ACTION_FOUND -> {
                    val device = extractDevice(intent) ?: return
                    val addr = device.address?.trim()?.uppercase() ?: return
                    val devType = safeDeviceType(device)
                    if (devType != BluetoothDevice.DEVICE_TYPE_UNKNOWN) {
                        discoveredDeviceTypes[addr] = devType
                    }
                    val devName = safeDeviceName(device).ifEmpty {
                        discoveredDeviceNames[addr].orEmpty()
                    }
                    if (devName.isNotEmpty()) {
                        discoveredDeviceNames[addr] = devName
                    }
                    val rssiShort = intent.getShortExtra(
                        BluetoothDevice.EXTRA_RSSI,
                        Short.MIN_VALUE
                    )
                    val rssi: Int? = if (rssiShort != Short.MIN_VALUE) rssiShort.toInt() else null
                    emitEvent(
                        mapOf(
                            "type" to "deviceFound",
                            "name" to devName,
                            "address" to addr,
                            "isBonded" to (safeBondState(device) == BluetoothDevice.BOND_BONDED),
                            "rssi" to rssi
                        )
                    )
                }

                BluetoothAdapter.ACTION_DISCOVERY_STARTED -> {
                    emitEvent(
                        mapOf(
                            "type" to "scanState",
                            "isScanning" to true
                        )
                    )
                }

                BluetoothAdapter.ACTION_DISCOVERY_FINISHED -> {
                    if (!isLeScanning) {
                        emitEvent(
                            mapOf(
                                "type" to "scanState",
                                "isScanning" to false
                            )
                        )
                    }
                }

                BluetoothDevice.ACTION_BOND_STATE_CHANGED -> {
                    val device = extractDevice(intent) ?: return
                    val bondState = intent.getIntExtra(
                        BluetoothDevice.EXTRA_BOND_STATE,
                        BluetoothDevice.BOND_NONE
                    )
                    emitEvent(
                        mapOf(
                            "type" to "bondState",
                            "address" to (device.address ?: ""),
                            "isBonded" to (bondState == BluetoothDevice.BOND_BONDED)
                        )
                    )
                }

                BluetoothDevice.ACTION_ACL_DISCONNECTED -> {
                    val device = extractDevice(intent) ?: return
                    val activeAddr = connectedAddress
                    if (!activeAddr.isNullOrEmpty() &&
                        activeAddr.equals(device.address, ignoreCase = true)
                    ) {
                        handleUnexpectedSocketLoss(
                            "Mất kết nối Bluetooth với xe (${safeDeviceName(device).ifEmpty { activeAddr }})"
                        )
                    }
                }

                BluetoothAdapter.ACTION_STATE_CHANGED -> {
                    val state = intent.getIntExtra(
                        BluetoothAdapter.EXTRA_STATE,
                        BluetoothAdapter.ERROR
                    )
                    if (state == BluetoothAdapter.STATE_TURNING_OFF ||
                        state == BluetoothAdapter.STATE_OFF
                    ) {
                        isLeScanning = false
                        mainHandler.removeCallbacks(stopLeScanRunnable)
                        emitEvent(
                            mapOf(
                                "type" to "scanState",
                                "isScanning" to false
                            )
                        )
                        if (hasAnyConnectionOrPending()) {
                            handleUnexpectedSocketLoss("Bluetooth trên điện thoại đã bị tắt")
                        }
                    }
                }
            }
        }
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        appContext = binding.applicationContext
        methodChannel = MethodChannel(binding.binaryMessenger, METHOD_CHANNEL).also {
            it.setMethodCallHandler(this)
        }
        eventChannel = EventChannel(binding.binaryMessenger, EVENT_CHANNEL).also {
            it.setStreamHandler(this)
        }
        registerBluetoothReceiverIfNeeded()
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        stopBleScanInternal(emitScanDoneIfClassicIdle = false)
        unregisterBluetoothReceiverIfNeeded()
        disconnectInternal(notifyFlutter = false, isUnexpected = false, reason = null)
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        eventChannel?.setStreamHandler(null)
        eventChannel = null
        eventSink = null
        appContext = null
        connectExecutor.shutdownNow()
        writeExecutor.shutdownNow()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        attachActivityBinding(binding)
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        attachActivityBinding(binding)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        detachActivityBinding()
    }

    override fun onDetachedFromActivity() {
        detachActivityBinding()
    }

    private fun attachActivityBinding(binding: ActivityPluginBinding) {
        activityBinding = binding
        activity = binding.activity
        binding.addRequestPermissionsResultListener(this)
        binding.addActivityResultListener(this)
    }

    private fun detachActivityBinding() {
        activityBinding?.removeRequestPermissionsResultListener(this)
        activityBinding?.removeActivityResultListener(this)
        activityBinding = null
        activity = null
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    private fun registerBluetoothReceiverIfNeeded() {
        val ctx = appContext ?: return
        if (receiverRegistered) return
        val filter = IntentFilter().apply {
            addAction(BluetoothDevice.ACTION_FOUND)
            addAction(BluetoothAdapter.ACTION_DISCOVERY_STARTED)
            addAction(BluetoothAdapter.ACTION_DISCOVERY_FINISHED)
            addAction(BluetoothDevice.ACTION_BOND_STATE_CHANGED)
            addAction(BluetoothDevice.ACTION_ACL_DISCONNECTED)
            addAction(BluetoothAdapter.ACTION_STATE_CHANGED)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ctx.registerReceiver(bluetoothReceiver, filter, Context.RECEIVER_EXPORTED)
        } else {
            ctx.registerReceiver(bluetoothReceiver, filter)
        }
        receiverRegistered = true
    }

    private fun unregisterBluetoothReceiverIfNeeded() {
        val ctx = appContext ?: return
        if (!receiverRegistered) return
        try {
            ctx.unregisterReceiver(bluetoothReceiver)
        } catch (_: IllegalArgumentException) {
        }
        receiverRegistered = false
    }

    private fun getBluetoothAdapter(): BluetoothAdapter? {
        val ctx = appContext ?: return null
        val manager = ctx.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        return manager?.adapter
    }

    private fun hasPerm(permission: String): Boolean {
        val ctx = appContext ?: return false
        return ContextCompat.checkSelfPermission(ctx, permission) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun hasConnectPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            hasPerm(Manifest.permission.BLUETOOTH_CONNECT)
        } else {
            true
        }
    }

    private fun hasScanPermissions(): Boolean {
        val hasLocation = hasPerm(Manifest.permission.ACCESS_FINE_LOCATION) ||
            hasPerm(Manifest.permission.ACCESS_COARSE_LOCATION)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            hasPerm(Manifest.permission.BLUETOOTH_SCAN) &&
                hasPerm(Manifest.permission.BLUETOOTH_CONNECT) &&
                hasLocation
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            hasLocation
        } else {
            true
        }
    }

    private fun missingPermissionsFor(forScan: Boolean): List<String> {
        val missing = mutableListOf<String>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            if (!hasPerm(Manifest.permission.BLUETOOTH_CONNECT)) {
                missing.add(Manifest.permission.BLUETOOTH_CONNECT)
            }
            if (forScan && !hasPerm(Manifest.permission.BLUETOOTH_SCAN)) {
                missing.add(Manifest.permission.BLUETOOTH_SCAN)
            }
        }
        if (forScan && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val hasLocation = hasPerm(Manifest.permission.ACCESS_FINE_LOCATION) ||
                hasPerm(Manifest.permission.ACCESS_COARSE_LOCATION)
            if (!hasLocation) {
                missing.add(Manifest.permission.ACCESS_FINE_LOCATION)
                missing.add(Manifest.permission.ACCESS_COARSE_LOCATION)
            }
        }
        return missing
    }

    private fun ensurePermissionsAsync(forScan: Boolean, callback: (Boolean) -> Unit) {
        val satisfied = if (forScan) hasScanPermissions() else hasConnectPermission()
        if (satisfied) {
            callback(true)
            return
        }

        val currentActivity = activity
        if (currentActivity == null) {
            callback(false)
            return
        }

        val missing = missingPermissionsFor(forScan)
        if (missing.isEmpty()) {
            callback(true)
            return
        }

        pendingPermissionCallback?.invoke(false)
        pendingPermissionForScan = forScan
        pendingPermissionCallback = callback

        ActivityCompat.requestPermissions(
            currentActivity,
            missing.toTypedArray(),
            REQ_PERMISSIONS
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ): Boolean {
        if (requestCode != REQ_PERMISSIONS) return false
        val cb = pendingPermissionCallback
        val forScan = pendingPermissionForScan
        pendingPermissionCallback = null
        val granted = if (forScan) hasScanPermissions() else hasConnectPermission()
        cb?.invoke(granted)
        return true
    }

    @SuppressLint("MissingPermission")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQ_ENABLE_BT) return false
        val cb = pendingEnableCallback
        pendingEnableCallback = null
        val adapter = getBluetoothAdapter()
        cb?.invoke(resultCode == Activity.RESULT_OK || adapter?.isEnabled == true)
        return true
    }

    @SuppressLint("MissingPermission")
    private fun startBleScanInternal(adapter: BluetoothAdapter): Boolean {
        val scanner: BluetoothLeScanner = adapter.bluetoothLeScanner ?: return false
        return try {
            if (isLeScanning) {
                scanner.stopScan(leScanCallback)
                isLeScanning = false
            }
            val settings = ScanSettings.Builder()
                .setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY)
                .build()
            scanner.startScan(null, settings, leScanCallback)
            isLeScanning = true
            mainHandler.removeCallbacks(stopLeScanRunnable)
            mainHandler.postDelayed(stopLeScanRunnable, BLE_SCAN_DURATION_MS)
            true
        } catch (e: Exception) {
            Log.w(TAG, "Unable to start BLE scan: ${e.message}")
            isLeScanning = false
            false
        }
    }

    @SuppressLint("MissingPermission")
    private fun stopBleScanInternal(emitScanDoneIfClassicIdle: Boolean) {
        mainHandler.removeCallbacks(stopLeScanRunnable)
        val wasScanning = isLeScanning
        isLeScanning = false
        val adapter = getBluetoothAdapter()
        if (wasScanning && adapter != null && adapter.isEnabled) {
            try {
                adapter.bluetoothLeScanner?.stopScan(leScanCallback)
            } catch (_: Exception) {
            }
        }
        if (emitScanDoneIfClassicIdle) {
            val classicDiscovering = try {
                adapter != null && hasScanPermissions() && adapter.isDiscovering
            } catch (_: SecurityException) {
                false
            }
            if (!classicDiscovering) {
                emitEvent(mapOf("type" to "scanState", "isScanning" to false))
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun stopAllScanning(adapter: BluetoothAdapter?) {
        stopBleScanInternal(emitScanDoneIfClassicIdle = false)
        if (adapter != null) {
            try {
                if (adapter.isDiscovering) {
                    adapter.cancelDiscovery()
                }
            } catch (_: SecurityException) {
            }
        }
    }

    @SuppressLint("MissingPermission")
    override fun onMethodCall(call: MethodCall, rawResult: MethodChannel.Result) {
        val result = SafeMethodResult(rawResult, mainHandler)
        val adapter = getBluetoothAdapter()

        when (call.method) {
            "getState" -> {
                val discovering = isLeScanning || (if (adapter != null && hasScanPermissions()) {
                    try {
                        adapter.isDiscovering
                    } catch (_: SecurityException) {
                        false
                    }
                } else {
                    false
                })
                result.success(
                    mapOf(
                        "isSupported" to (adapter != null),
                        "isEnabled" to (adapter?.isEnabled == true),
                        "isDiscovering" to discovering,
                        "connectedAddress" to connectedAddress
                    )
                )
            }

            "ensurePermissions" -> {
                val forScan = call.argument<Boolean>("forScan") ?: false
                ensurePermissionsAsync(forScan) { granted ->
                    result.success(granted)
                }
            }

            "requestEnable" -> {
                if (adapter == null) {
                    result.error("UNSUPPORTED", "Thiết bị không có phần cứng Bluetooth", null)
                    return
                }
                if (adapter.isEnabled) {
                    result.success(true)
                    return
                }
                ensurePermissionsAsync(forScan = false) { granted ->
                    if (!granted) {
                        result.error(
                            "PERMISSION_DENIED",
                            "Chưa được cấp quyền Bluetooth (BLUETOOTH_CONNECT)",
                            null
                        )
                        return@ensurePermissionsAsync
                    }
                    val act = activity
                    if (act == null) {
                        result.success(adapter.isEnabled)
                        return@ensurePermissionsAsync
                    }
                    pendingEnableCallback?.invoke(false)
                    pendingEnableCallback = { enabled -> result.success(enabled) }
                    try {
                        val enableIntent = Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE)
                        act.startActivityForResult(enableIntent, REQ_ENABLE_BT)
                    } catch (e: Exception) {
                        pendingEnableCallback = null
                        result.error("ENABLE_FAILED", "Không thể bật Bluetooth: ${e.message}", null)
                    }
                }
            }

            "getBondedDevices" -> {
                if (adapter == null) {
                    result.success(emptyList<Map<String, Any?>>())
                    return
                }
                ensurePermissionsAsync(forScan = false) { granted ->
                    if (!granted) {
                        result.error(
                            "PERMISSION_DENIED",
                            "Cần cấp quyền Bluetooth để xem danh sách thiết bị HC-06 đã ghép đôi",
                            null
                        )
                        return@ensurePermissionsAsync
                    }
                    result.success(readBondedDeviceMaps(adapter))
                }
            }

            "startScan" -> {
                if (adapter == null) {
                    result.error("UNSUPPORTED", "Thiết bị không hỗ trợ Bluetooth", null)
                    return
                }
                ensurePermissionsAsync(forScan = true) { granted ->
                    if (!granted) {
                        result.error(
                            "PERMISSION_DENIED",
                            "Cần cấp quyền Dò tìm Bluetooth & Vị trí để quét sóng module HC-06",
                            null
                        )
                        return@ensurePermissionsAsync
                    }
                    if (!adapter.isEnabled) {
                        result.error(
                            "BLUETOOTH_OFF",
                            "Bluetooth đang tắt. Hãy bật Bluetooth trước khi dò sóng HC-06.",
                            null
                        )
                        return@ensurePermissionsAsync
                    }

                    for (bonded in readBondedDeviceMaps(adapter)) {
                        emitEvent(
                            mapOf(
                                "type" to "deviceFound",
                                "name" to bonded["name"],
                                "address" to bonded["address"],
                                "isBonded" to true,
                                "rssi" to null
                            )
                        )
                    }

                    try {
                        if (adapter.isDiscovering) {
                            adapter.cancelDiscovery()
                        }
                        val classicStarted = adapter.startDiscovery()
                        val bleStarted = startBleScanInternal(adapter)
                        val started = classicStarted || bleStarted
                        if (!started && !isLocationServiceEnabled()) {
                            result.error(
                                "LOCATION_OFF",
                                "Hãy bật Vị trí (GPS) trên thanh trạng thái điện thoại để Android cho phép dò sóng Bluetooth (HC-06).",
                                null
                            )
                            return@ensurePermissionsAsync
                        }
                        if (started) {
                            emitEvent(mapOf("type" to "scanState", "isScanning" to true))
                        }
                        result.success(started)
                    } catch (e: SecurityException) {
                        result.error("SECURITY_ERROR", "Thiếu quyền quét Bluetooth: ${e.message}", null)
                    }
                }
            }

            "stopScan" -> {
                stopAllScanning(adapter)
                emitEvent(mapOf("type" to "scanState", "isScanning" to false))
                result.success(null)
            }

            "connect" -> {
                val rawAddress = call.argument<String>("address")?.trim()?.uppercase() ?: ""
                if (adapter == null) {
                    result.error("UNSUPPORTED", "Thiết bị không hỗ trợ Bluetooth", null)
                    return
                }
                if (!BluetoothAdapter.checkBluetoothAddress(rawAddress)) {
                    result.error("INVALID_ADDRESS", "Địa chỉ MAC Bluetooth không hợp lệ: $rawAddress", null)
                    return
                }

                ensurePermissionsAsync(forScan = false) { granted ->
                    if (!granted) {
                        result.error(
                            "PERMISSION_DENIED",
                            "Chưa cấp quyền kết nối Bluetooth (BLUETOOTH_CONNECT)",
                            null
                        )
                        return@ensurePermissionsAsync
                    }
                    if (!adapter.isEnabled) {
                        result.error("BLUETOOTH_OFF", "Bluetooth đang tắt. Hãy bật Bluetooth để kết nối xe.", null)
                        return@ensurePermissionsAsync
                    }

                    val myGen = connectGeneration.incrementAndGet()
                    connectExecutor.execute {
                        connectDeviceBlocking(adapter, rawAddress, myGen, result)
                    }
                }
            }

            "write" -> {
                val payload = call.argument<String>("data") ?: ""
                if (payload.isEmpty()) {
                    result.success(null)
                    return
                }
                writeExecutor.execute {
                    val classicOut: OutputStream?
                    val activeGatt: BluetoothGatt?
                    val activeTxChar: BluetoothGattCharacteristic?
                    synchronized(socketLock) {
                        classicOut = if (connectedSocket != null) connectedOutput else null
                        activeGatt = connectedGatt
                        activeTxChar = bleTxCharacteristic
                    }

                    when {
                        classicOut != null -> {
                            try {
                                classicOut.write(payload.toByteArray(Charsets.UTF_8))
                                classicOut.flush()
                                result.success(null)
                            } catch (e: IOException) {
                                handleUnexpectedSocketLoss("Mất kết nối Bluetooth khi gửi lệnh tới HC-06")
                                result.error("WRITE_FAILED", e.message ?: "Lỗi ghi Bluetooth SPP", null)
                            }
                        }

                        activeGatt != null && activeTxChar != null -> {
                            val err = writeBlePayloadBlocking(activeGatt, activeTxChar, payload)
                            if (err == null) {
                                result.success(null)
                            } else {
                                result.error("WRITE_FAILED", err, null)
                            }
                        }

                        else -> {
                            result.error("NOT_CONNECTED", "Chưa kết nối tới module HC-06", null)
                        }
                    }
                }
            }

            "disconnect" -> {
                connectGeneration.incrementAndGet()
                disconnectInternal(notifyFlutter = false, isUnexpected = false, reason = null)
                result.success(null)
            }

            else -> result.notImplemented()
        }
    }

    @SuppressLint("MissingPermission")
    private fun connectDeviceBlocking(
        adapter: BluetoothAdapter,
        address: String,
        generation: Int,
        result: SafeMethodResult
    ) {
        disconnectInternal(notifyFlutter = false, isUnexpected = false, reason = null)

        if (generation != connectGeneration.get()) {
            result.error("CANCELLED", "Đã hủy kết nối Bluetooth", null)
            return
        }

        stopAllScanning(adapter)

        val device: BluetoothDevice = try {
            adapter.getRemoteDevice(address)
        } catch (_: IllegalArgumentException) {
            result.error("INVALID_ADDRESS", "Không tìm thấy địa chỉ Bluetooth $address", null)
            return
        }

        val reportedType = safeDeviceType(device)
        val cachedType = discoveredDeviceTypes[address] ?: BluetoothDevice.DEVICE_TYPE_UNKNOWN
        val effectiveType = if (reportedType != BluetoothDevice.DEVICE_TYPE_UNKNOWN) {
            reportedType
        } else {
            cachedType
        }
        val seenOverBle = leSeenAddresses.contains(address)

        Log.i(
            TAG,
            "connectDeviceBlocking addr=$address name=${safeDeviceName(device)} reportedType=$reportedType cachedType=$cachedType seenOverBle=$seenOverBle"
        )

        // Pure BLE module (e.g. HC-06 BLE / HM-10 / AT-09 / JDY-xx / BT05): connect directly via GATT
        if (effectiveType == BluetoothDevice.DEVICE_TYPE_LE ||
            (effectiveType == BluetoothDevice.DEVICE_TYPE_UNKNOWN && seenOverBle)
        ) {
            val bleErr = tryConnectBleGattBlocking(device, address, generation, result)
            if (bleErr == null) return
            if (generation != connectGeneration.get()) {
                result.error("CANCELLED", "Đã hủy kết nối Bluetooth", null)
                return
            }
            // If BLE unexpectedly failed on an UNKNOWN device, give Classic RFCOMM a shot
            if (effectiveType == BluetoothDevice.DEVICE_TYPE_UNKNOWN) {
                val classicErr = tryConnectRfcommBlocking(device, address, generation, result)
                if (classicErr == null) return
            }
            val devLabel = resolveDeviceLabel(device, address)
            result.error(
                "CONNECT_FAILED",
                "Không thể kết nối BLE tới $devLabel. ($bleErr)",
                null
            )
            return
        }

        // Classic or Dual-mode: try RFCOMM SPP first, then automatically fall back to BLE GATT UART
        val classicErr = tryConnectRfcommBlocking(device, address, generation, result)
        if (classicErr == null) return

        if (generation != connectGeneration.get()) {
            result.error("CANCELLED", "Đã hủy kết nối Bluetooth", null)
            return
        }

        // Re-check device type after Classic attempt (Android stack often discovers BLE type during paging)
        val postClassicType = safeDeviceType(device)
        if (postClassicType == BluetoothDevice.DEVICE_TYPE_LE ||
            postClassicType == BluetoothDevice.DEVICE_TYPE_DUAL ||
            postClassicType == BluetoothDevice.DEVICE_TYPE_UNKNOWN ||
            seenOverBle
        ) {
            Log.i(TAG, "Classic RFCOMM failed ($classicErr); falling back to BLE GATT for $address")
            val bleErr = tryConnectBleGattBlocking(device, address, generation, result)
            if (bleErr == null) return
            if (generation != connectGeneration.get()) {
                result.error("CANCELLED", "Đã hủy kết nối Bluetooth", null)
                return
            }
            val devLabel = resolveDeviceLabel(device, address)
            result.error(
                "CONNECT_FAILED",
                "Không thể kết nối tới $devLabel qua cả Bluetooth Classic & BLE. Hãy kiểm tra nguồn xe và chắc chắn đèn HC-06 đang nhấp nháy. (Classic: $classicErr | BLE: $bleErr)",
                null
            )
            return
        }

        val devLabel = resolveDeviceLabel(device, address)
        result.error(
            "CONNECT_FAILED",
            "Không thể kết nối tới $devLabel. Hãy chắc chắn xe đang bật, đèn HC-06 đang nhấp nháy (chưa nối máy khác) và nhập mã PIN 1234 hoặc 0000 nếu được hỏi. ($classicErr)",
            null
        )
    }

    /**
     * Attempts Bluetooth Classic RFCOMM SPP connection.
     * Returns `null` if connected (and replies to [result]), or an error string if failed.
     */
    @SuppressLint("MissingPermission")
    private fun tryConnectRfcommBlocking(
        device: BluetoothDevice,
        address: String,
        generation: Int,
        result: SafeMethodResult
    ): String? {
        var bondWaitLoops = 0
        while (safeBondState(device) == BluetoothDevice.BOND_BONDING &&
            bondWaitLoops < 30 &&
            generation == connectGeneration.get()
        ) {
            try {
                Thread.sleep(300)
            } catch (_: InterruptedException) {
                break
            }
            bondWaitLoops++
        }

        val factories: List<Pair<String, () -> BluetoothSocket>> = listOf(
            "RFCOMM_SECURE" to { device.createRfcommSocketToServiceRecord(SPP_UUID) },
            "RFCOMM_INSECURE" to { device.createInsecureRfcommSocketToServiceRecord(SPP_UUID) },
            "RFCOMM_CHANNEL_1" to {
                val method = device.javaClass.getMethod(
                    "createRfcommSocket",
                    Int::class.javaPrimitiveType
                )
                method.invoke(device, 1) as BluetoothSocket
            }
        )

        var lastException: Exception? = null

        for ((index, pair) in factories.withIndex()) {
            if (generation != connectGeneration.get()) {
                return "CANCELLED"
            }

            var candidate: BluetoothSocket? = null
            try {
                candidate = pair.second.invoke()
                synchronized(socketLock) {
                    connectingSocket = candidate
                }

                candidate.connect()

                if (generation != connectGeneration.get()) {
                    try {
                        candidate.close()
                    } catch (_: IOException) {
                    }
                    return "CANCELLED"
                }

                val input = candidate.inputStream
                val output = candidate.outputStream
                synchronized(socketLock) {
                    intentionalDisconnect = false
                    connectingSocket = null
                    connectedSocket = candidate
                    connectedInput = input
                    connectedOutput = output
                    connectedAddress = device.address ?: address
                }

                startReaderThread(candidate, input, device)

                val resolvedName = resolveDeviceLabel(device, address)
                Log.i(TAG, "Connected via Classic ${pair.first} to $resolvedName ($address)")
                result.success(
                    mapOf(
                        "name" to resolvedName,
                        "address" to (device.address ?: address),
                        "isBonded" to (safeBondState(device) == BluetoothDevice.BOND_BONDED)
                    )
                )
                return null
            } catch (e: Exception) {
                lastException = e
                synchronized(socketLock) {
                    if (connectingSocket === candidate) {
                        connectingSocket = null
                    }
                }
                try {
                    candidate?.close()
                } catch (_: IOException) {
                }

                if (generation != connectGeneration.get()) {
                    return "CANCELLED"
                }

                // If Android just determined the remote device is pure BLE, stop wasting time on Classic retries
                if (safeDeviceType(device) == BluetoothDevice.DEVICE_TYPE_LE) {
                    Log.i(TAG, "Device $address identified as BLE during ${pair.first}; aborting Classic retries")
                    break
                }

                if (index < factories.lastIndex) {
                    try {
                        Thread.sleep(200)
                    } catch (_: InterruptedException) {
                    }
                }
            }
        }

        return lastException?.message ?: "RFCOMM timeout"
    }

    /**
     * Attempts BLE GATT UART connection (supports HM-10 / HC-06 BLE / AT-09 / JDY-xx / BT05 / NUS / generic UART).
     * Returns `null` if connected (and replies to [result]), or an error string if failed.
     */
    @SuppressLint("MissingPermission")
    private fun tryConnectBleGattBlocking(
        device: BluetoothDevice,
        address: String,
        generation: Int,
        result: SafeMethodResult
    ): String? {
        val ctx = appContext ?: return "Application context unavailable"
        val readyLatch = CountDownLatch(1)
        var connectError: String? = null
        var resolvedTx: BluetoothGattCharacteristic? = null
        var resolvedRx: BluetoothGattCharacteristic? = null
        var activeGattRef: BluetoothGatt? = null

        val gattCallback = object : BluetoothGattCallback() {
            override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
                Log.i(TAG, "BLE onConnectionStateChange addr=$address status=$status newState=$newState")
                if (newState == BluetoothProfile.STATE_CONNECTED && status == BluetoothGatt.GATT_SUCCESS) {
                    if (generation != connectGeneration.get()) {
                        gatt.disconnect()
                        gatt.close()
                        connectError = "CANCELLED"
                        readyLatch.countDown()
                        return
                    }
                    if (!gatt.discoverServices()) {
                        connectError = "Không thể khởi chạy discoverServices() trên module BLE"
                        readyLatch.countDown()
                    }
                } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                    val wasEstablished = synchronized(socketLock) {
                        connectedGatt === gatt && !intentionalDisconnect
                    }
                    if (wasEstablished) {
                        val label = resolveDeviceLabel(device, address)
                        handleUnexpectedSocketLoss(
                            "Mất kết nối Bluetooth BLE với $label (status=$status)"
                        )
                    } else {
                        connectError = if (status != BluetoothGatt.GATT_SUCCESS) {
                            "BLE ngắt kết nối (GATT status=$status)"
                        } else {
                            "Thiết bị BLE đã đóng kết nối"
                        }
                        readyLatch.countDown()
                    }
                }
            }

            override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
                if (status != BluetoothGatt.GATT_SUCCESS) {
                    connectError = "discoverServices thất bại (status=$status)"
                    readyLatch.countDown()
                    return
                }
                val pair = selectBleUartCharacteristics(gatt)
                if (pair == null) {
                    connectError = "Module BLE không có dịch vụ UART (FFE0/FFE1 hoặc NUS) để truyền lệnh"
                    readyLatch.countDown()
                    return
                }
                resolvedTx = pair.first
                resolvedRx = pair.second
                Log.i(
                    TAG,
                    "BLE UART selected: tx=${resolvedTx?.uuid} (props=0x${resolvedTx?.properties?.toString(16)}), rx=${resolvedRx?.uuid}"
                )
                readyLatch.countDown()
            }

            override fun onDescriptorWrite(
                gatt: BluetoothGatt,
                descriptor: BluetoothGattDescriptor,
                status: Int
            ) {
                Log.i(TAG, "BLE onDescriptorWrite uuid=${descriptor.uuid} status=$status")
                bleDescriptorLatch?.countDown()
            }

            override fun onCharacteristicWrite(
                gatt: BluetoothGatt,
                characteristic: BluetoothGattCharacteristic,
                status: Int
            ) {
                bleWriteStatus = status
                bleWriteLatch?.countDown()
            }

            override fun onCharacteristicChanged(
                gatt: BluetoothGatt,
                characteristic: BluetoothGattCharacteristic,
                value: ByteArray
            ) {
                handleBleIncomingBytes(value)
            }

            @Deprecated("Deprecated in API 33")
            override fun onCharacteristicChanged(
                gatt: BluetoothGatt,
                characteristic: BluetoothGattCharacteristic
            ) {
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                    @Suppress("DEPRECATION")
                    val bytes = characteristic.value ?: return
                    handleBleIncomingBytes(bytes)
                }
            }
        }

        val gatt = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                device.connectGatt(ctx, false, gattCallback, BluetoothDevice.TRANSPORT_LE)
            } else {
                device.connectGatt(ctx, false, gattCallback)
            }
        } catch (e: Exception) {
            return e.message ?: "connectGatt failed"
        }

        if (gatt == null) {
            return "Android không thể khởi tạo kết nối BLE GATT"
        }

        activeGattRef = gatt
        synchronized(socketLock) {
            connectingGatt = gatt
        }

        val completed = try {
            readyLatch.await(BLE_CONNECT_TIMEOUT_MS, TimeUnit.MILLISECONDS)
        } catch (_: InterruptedException) {
            false
        }

        if (!completed || connectError != null || resolvedTx == null || generation != connectGeneration.get()) {
            synchronized(socketLock) {
                if (connectingGatt === activeGattRef) {
                    connectingGatt = null
                }
            }
            try {
                gatt.disconnect()
                gatt.close()
            } catch (_: Exception) {
            }
            return connectError ?: if (generation != connectGeneration.get()) "CANCELLED" else "BLE GATT timeout"
        }

        // Subscribe to RX UART notifications if available
        val rxChar = resolvedRx
        if (rxChar != null) {
            enableBleNotificationsBlocking(gatt, rxChar)
        }

        synchronized(socketLock) {
            intentionalDisconnect = false
            connectingGatt = null
            connectedGatt = gatt
            bleTxCharacteristic = resolvedTx
            bleRxCharacteristic = rxChar
            connectedAddress = device.address ?: address
        }

        val resolvedName = resolveDeviceLabel(device, address)
        Log.i(TAG, "Connected via BLE GATT UART to $resolvedName ($address)")
        result.success(
            mapOf(
                "name" to resolvedName,
                "address" to (device.address ?: address),
                "isBonded" to (safeBondState(device) == BluetoothDevice.BOND_BONDED)
            )
        )
        return null
    }

    private fun selectBleUartCharacteristics(
        gatt: BluetoothGatt
    ): Pair<BluetoothGattCharacteristic, BluetoothGattCharacteristic?>? {
        val services = gatt.services.orEmpty()
        for (svc in services) {
            val charSummary = svc.characteristics.joinToString { c ->
                "${c.uuid}(props=0x${c.properties.toString(16)})"
            }
            Log.i(TAG, "BLE Service ${svc.uuid}: [$charSummary]")
        }

        // Priority 1: HM-10 / HC-06 BLE / JDY-xx / AT-09 / BT05 (FFE0 -> FFE1/FFE2)
        val ffe0 = gatt.getService(UUID_FFE0)
        if (ffe0 != null) {
            val ffe1 = ffe0.getCharacteristic(UUID_FFE1)
            val ffe2 = ffe0.getCharacteristic(UUID_FFE2)
            val tx = listOfNotNull(ffe2, ffe1).firstOrNull { isWritable(it) }
                ?: ffe0.characteristics.firstOrNull { isWritable(it) }
            val rx = listOfNotNull(ffe1, ffe2).firstOrNull { isNotifiable(it) }
                ?: ffe0.characteristics.firstOrNull { isNotifiable(it) }
            if (tx != null) return tx to rx
        }

        // Priority 2: Nordic UART Service (NUS)
        val nus = gatt.getService(UUID_NUS_SVC)
        if (nus != null) {
            val tx = nus.getCharacteristic(UUID_NUS_TX)?.takeIf { isWritable(it) }
                ?: nus.characteristics.firstOrNull { isWritable(it) }
            val rx = nus.getCharacteristic(UUID_NUS_RX)?.takeIf { isNotifiable(it) }
                ?: nus.characteristics.firstOrNull { isNotifiable(it) }
            if (tx != null) return tx to rx
        }

        // Priority 3: FFF0 or Microchip ISSC
        for (preferredUuid in listOf(UUID_FFF0, UUID_ISSC_SVC)) {
            val svc = gatt.getService(preferredUuid) ?: continue
            val tx = svc.characteristics.firstOrNull { isWritable(it) }
            val rx = svc.characteristics.firstOrNull { isNotifiable(it) }
            if (tx != null) return tx to rx
        }

        // Priority 4: Any custom non-standard service with a writable characteristic
        for (svc in services) {
            if (svc.uuid.toString().lowercase() in STANDARD_NON_UART_SERVICES) continue
            val tx = svc.characteristics.firstOrNull { isWritable(it) } ?: continue
            val rx = svc.characteristics.firstOrNull { isNotifiable(it) }
            return tx to rx
        }

        return null
    }

    private fun isWritable(c: BluetoothGattCharacteristic): Boolean {
        val props = c.properties
        return (props and BluetoothGattCharacteristic.PROPERTY_WRITE) != 0 ||
            (props and BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE) != 0
    }

    private fun isNotifiable(c: BluetoothGattCharacteristic): Boolean {
        val props = c.properties
        return (props and BluetoothGattCharacteristic.PROPERTY_NOTIFY) != 0 ||
            (props and BluetoothGattCharacteristic.PROPERTY_INDICATE) != 0
    }

    @SuppressLint("MissingPermission")
    private fun enableBleNotificationsBlocking(
        gatt: BluetoothGatt,
        rxChar: BluetoothGattCharacteristic
    ) {
        try {
            gatt.setCharacteristicNotification(rxChar, true)
            val cccd = rxChar.getDescriptor(CCCD_UUID) ?: return
            val value = if ((rxChar.properties and BluetoothGattCharacteristic.PROPERTY_NOTIFY) != 0) {
                BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
            } else {
                BluetoothGattDescriptor.ENABLE_INDICATION_VALUE
            }
            val latch = CountDownLatch(1)
            bleDescriptorLatch = latch
            val started = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                gatt.writeDescriptor(cccd, value) == BluetoothStatusCodes.SUCCESS
            } else {
                @Suppress("DEPRECATION")
                cccd.value = value
                @Suppress("DEPRECATION")
                gatt.writeDescriptor(cccd)
            }
            if (started) {
                latch.await(1_000L, TimeUnit.MILLISECONDS)
            }
        } catch (e: Exception) {
            Log.w(TAG, "Failed to enable BLE notifications: ${e.message}")
        } finally {
            bleDescriptorLatch = null
        }
    }

    @SuppressLint("MissingPermission")
    private fun writeBlePayloadBlocking(
        gatt: BluetoothGatt,
        txChar: BluetoothGattCharacteristic,
        payload: String
    ): String? {
        val allBytes = payload.toByteArray(Charsets.UTF_8)
        val writeType = if ((txChar.properties and BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE) != 0) {
            BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE
        } else {
            BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
        }

        var offset = 0
        while (offset < allBytes.size) {
            val end = minOf(offset + BLE_CHUNK_SIZE, allBytes.size)
            val chunk = allBytes.copyOfRange(offset, end)
            val latch = CountDownLatch(1)
            bleWriteStatus = BluetoothGatt.GATT_FAILURE
            bleWriteLatch = latch

            val initiated = try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    gatt.writeCharacteristic(txChar, chunk, writeType) == BluetoothStatusCodes.SUCCESS
                } else {
                    @Suppress("DEPRECATION")
                    txChar.writeType = writeType
                    @Suppress("DEPRECATION")
                    txChar.value = chunk
                    @Suppress("DEPRECATION")
                    gatt.writeCharacteristic(txChar)
                }
            } catch (e: Exception) {
                bleWriteLatch = null
                return e.message ?: "Lỗi ghi BLE GATT"
            }

            if (!initiated) {
                bleWriteLatch = null
                return "Không thể gửi gói dữ liệu qua BLE GATT"
            }

            val done = try {
                latch.await(BLE_WRITE_TIMEOUT_MS, TimeUnit.MILLISECONDS)
            } catch (_: InterruptedException) {
                false
            }
            bleWriteLatch = null

            if (!done) {
                return "Timeout khi gửi lệnh qua BLE"
            }
            if (bleWriteStatus != BluetoothGatt.GATT_SUCCESS) {
                return "BLE ghi thất bại (status=$bleWriteStatus)"
            }
            offset = end
        }
        return null
    }

    private fun handleBleIncomingBytes(bytes: ByteArray) {
        if (bytes.isEmpty()) return
        val chunk = String(bytes, Charsets.UTF_8)
        emitEvent(
            mapOf(
                "type" to "data",
                "chunk" to chunk
            )
        )
    }

    private fun startReaderThread(
        socket: BluetoothSocket,
        input: InputStream,
        device: BluetoothDevice
    ) {
        val thread = Thread({
            val buffer = ByteArray(512)
            try {
                while (!Thread.currentThread().isInterrupted) {
                    val bytesRead = input.read(buffer)
                    if (bytesRead < 0) {
                        break
                    }
                    if (bytesRead > 0) {
                        val chunk = String(buffer, 0, bytesRead, Charsets.UTF_8)
                        emitEvent(
                            mapOf(
                                "type" to "data",
                                "chunk" to chunk
                            )
                        )
                    }
                }
            } catch (_: IOException) {
            } finally {
                val shouldNotify = synchronized(socketLock) {
                    connectedSocket === socket && !intentionalDisconnect
                }
                if (shouldNotify) {
                    val label = resolveDeviceLabel(device, device.address ?: "HC-06")
                    handleUnexpectedSocketLoss(
                        "Mất kết nối Bluetooth với $label (kiểm tra nguồn xe hoặc khoảng cách)"
                    )
                }
            }
        }, "shooboosha-hc06-rx")
        thread.isDaemon = true
        readerThread = thread
        thread.start()
    }

    private fun hasAnyConnectionOrPending(): Boolean {
        return synchronized(socketLock) {
            connectedSocket != null ||
                connectingSocket != null ||
                connectedGatt != null ||
                connectingGatt != null
        }
    }

    private fun handleUnexpectedSocketLoss(reason: String) {
        disconnectInternal(
            notifyFlutter = true,
            isUnexpected = true,
            reason = reason
        )
    }

    @SuppressLint("MissingPermission")
    private fun disconnectInternal(
        notifyFlutter: Boolean,
        isUnexpected: Boolean,
        reason: String?
    ) {
        var hadActiveConnection = false
        val pendingToClose: BluetoothSocket?
        val activeToClose: BluetoothSocket?
        val inToClose: InputStream?
        val outToClose: OutputStream?
        val pendingGattToClose: BluetoothGatt?
        val activeGattToClose: BluetoothGatt?

        synchronized(socketLock) {
            if (!isUnexpected) {
                intentionalDisconnect = true
            }
            hadActiveConnection = connectedSocket != null || connectedGatt != null
            pendingToClose = connectingSocket
            activeToClose = connectedSocket
            inToClose = connectedInput
            outToClose = connectedOutput
            pendingGattToClose = connectingGatt
            activeGattToClose = connectedGatt

            connectingSocket = null
            connectedSocket = null
            connectedInput = null
            connectedOutput = null
            connectingGatt = null
            connectedGatt = null
            bleTxCharacteristic = null
            bleRxCharacteristic = null
            connectedAddress = null
        }

        bleWriteLatch?.countDown()
        bleDescriptorLatch?.countDown()

        try {
            pendingToClose?.close()
        } catch (_: IOException) {
        }
        try {
            inToClose?.close()
        } catch (_: IOException) {
        }
        try {
            outToClose?.close()
        } catch (_: IOException) {
        }
        try {
            activeToClose?.close()
        } catch (_: IOException) {
        }
        try {
            pendingGattToClose?.disconnect()
            pendingGattToClose?.close()
        } catch (_: Exception) {
        }
        try {
            activeGattToClose?.disconnect()
            activeGattToClose?.close()
        } catch (_: Exception) {
        }

        readerThread?.interrupt()
        readerThread = null

        if (notifyFlutter && hadActiveConnection) {
            emitEvent(
                mapOf(
                    "type" to "disconnected",
                    "reason" to reason,
                    "isUnexpected" to isUnexpected
                )
            )
        }
    }

    @SuppressLint("MissingPermission")
    private fun readBondedDeviceMaps(adapter: BluetoothAdapter): List<Map<String, Any?>> {
        val bondedSet: Set<BluetoothDevice> = try {
            adapter.bondedDevices ?: emptySet()
        } catch (_: SecurityException) {
            emptySet()
        }
        return bondedSet
            .sortedWith(
                compareByDescending<BluetoothDevice> { isHc06CandidateName(safeDeviceName(it)) }
                    .thenBy { safeDeviceName(it).lowercase() }
            )
            .map { device ->
                val addr = device.address?.trim()?.uppercase() ?: ""
                val devType = safeDeviceType(device)
                if (addr.isNotEmpty() && devType != BluetoothDevice.DEVICE_TYPE_UNKNOWN) {
                    discoveredDeviceTypes[addr] = devType
                }
                mapOf(
                    "name" to safeDeviceName(device),
                    "address" to addr,
                    "isBonded" to true,
                    "rssi" to null
                )
            }
    }

    private fun resolveDeviceLabel(device: BluetoothDevice, fallbackAddress: String): String {
        val direct = safeDeviceName(device)
        if (direct.isNotEmpty()) return direct
        val cached = discoveredDeviceNames[fallbackAddress.uppercase()].orEmpty()
        if (cached.isNotEmpty()) return cached
        return "HC-06"
    }

    private fun isHc06CandidateName(name: String): Boolean {
        val upper = name.uppercase()
        return upper.contains("HC-06") ||
            upper.contains("HC06") ||
            upper.contains("HC-05") ||
            upper.contains("HC05") ||
            upper.contains("ROBOT") ||
            upper.contains("CUU_HOA") ||
            upper.contains("SHOOBOOSHA")
    }

    @SuppressLint("MissingPermission")
    private fun safeDeviceName(device: BluetoothDevice): String {
        return try {
            device.name?.trim() ?: ""
        } catch (_: SecurityException) {
            ""
        }
    }

    @SuppressLint("MissingPermission")
    private fun safeDeviceType(device: BluetoothDevice): Int {
        return try {
            device.type
        } catch (_: SecurityException) {
            BluetoothDevice.DEVICE_TYPE_UNKNOWN
        }
    }

    @SuppressLint("MissingPermission")
    private fun safeBondState(device: BluetoothDevice): Int {
        return try {
            device.bondState
        } catch (_: SecurityException) {
            BluetoothDevice.BOND_NONE
        }
    }

    private fun isLocationServiceEnabled(): Boolean {
        val ctx = appContext ?: return true
        val lm = ctx.getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return true
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            lm.isLocationEnabled
        } else {
            @Suppress("DEPRECATION")
            lm.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
                lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
        }
    }

    private fun extractDevice(intent: Intent): BluetoothDevice? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
        }
    }

    private fun emitEvent(payload: Map<String, Any?>) {
        mainHandler.post {
            eventSink?.success(payload)
        }
    }

    private class SafeMethodResult(
        private val delegate: MethodChannel.Result,
        private val handler: Handler
    ) {
        private val replied = AtomicBoolean(false)

        fun success(value: Any?) {
            if (!replied.compareAndSet(false, true)) return
            handler.post { delegate.success(value) }
        }

        fun error(code: String, message: String?, details: Any?) {
            if (!replied.compareAndSet(false, true)) return
            handler.post { delegate.error(code, message, details) }
        }

        fun notImplemented() {
            if (!replied.compareAndSet(false, true)) return
            handler.post { delegate.notImplemented() }
        }
    }
}
