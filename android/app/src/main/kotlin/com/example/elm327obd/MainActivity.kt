package com.example.elm327obd

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.UUID
import java.util.concurrent.Executors

/**
 * Bluetooth Classic (SPP / RFCOMM) link for ELM327 adapters.
 *
 * Method channel "elm327obd/bt_classic":
 *   permissions() -> Boolean        ask for BLUETOOTH_CONNECT on Android 12+
 *   bonded() -> List<Map>           paired devices: {name, address}
 *   connect(address) -> null        opens the RFCOMM socket (throws on failure)
 *   write(bytes) -> null
 *   disconnect() -> null
 * Event channel "elm327obd/bt_classic/data": incoming byte arrays; the stream
 * ends (endOfStream) when the link drops.
 * Event channel "elm327obd/bt_classic/discovery": listening starts a search;
 * each found device is {address, name, paired, rssi}; ends when the search does.
 * Method cancelDiscovery() stops it.
 */
class MainActivity : FlutterActivity() {
    private val spp: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
    private val io = Executors.newCachedThreadPool()
    private val main = Handler(Looper.getMainLooper())

    @Volatile private var socket: BluetoothSocket? = null
    private var sink: EventChannel.EventSink? = null
    private var discoverySink: EventChannel.EventSink? = null
    private var discoveryReceiver: BroadcastReceiver? = null
    private var pendingPermission: MethodChannel.Result? = null

    private val adapter: BluetoothAdapter?
        get() = (getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager?)?.adapter

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        EventChannel(messenger, "elm327obd/bt_classic/data").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { sink = events }
            override fun onCancel(arguments: Any?) { sink = null }
        })

        // Wi-Fi OBD adapters have no internet, so Android may route sockets
        // over mobile data instead. Binding the process to the Wi-Fi network
        // makes the adapter reachable.
        MethodChannel(messenger, "elm327obd/net").setMethodCallHandler { call, result ->
            when (call.method) {
                "bindToWifi" -> result.success(bindToWifi())
                "unbind" -> { connectivity()?.bindProcessToNetwork(null); result.success(null) }
                else -> result.notImplemented()
            }
        }

        EventChannel(messenger, "elm327obd/bt_classic/discovery").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { startDiscovery(events) }
            override fun onCancel(arguments: Any?) { stopDiscovery() }
        })

        MethodChannel(messenger, "elm327obd/bt_classic").setMethodCallHandler { call, result ->
            when (call.method) {
                "permissions" -> requestPermission(result)
                "bonded" -> bonded(result)
                "connect" -> connect(call.argument<String>("address")!!, result)
                "write" -> write(call.argument<ByteArray>("data")!!, result)
                "disconnect" -> { closeSocket(); result.success(null) }
                "cancelDiscovery" -> { stopDiscovery(); result.success(null) }
                else -> result.notImplemented()
            }
        }
    }

    private fun connectivity(): ConnectivityManager? =
        getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager?

    private fun bindToWifi(): Boolean {
        val cm = connectivity() ?: return false
        for (network in cm.allNetworks) {
            val caps = cm.getNetworkCapabilities(network) ?: continue
            if (caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) {
                return cm.bindProcessToNetwork(network)
            }
        }
        return false
    }

    /** Connect + scan on Android 12+; location on 11 and older (discovery needs it there). */
    private val neededPermissions: Array<String>
        get() = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S)
            arrayOf(Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_SCAN)
        else arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)

    private fun granted(p: String) =
        ContextCompat.checkSelfPermission(this, p) == PackageManager.PERMISSION_GRANTED

    /** Enough to list paired devices and connect. */
    private fun hasPermission(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.S || granted(Manifest.permission.BLUETOOTH_CONNECT)

    private fun hasAllPermissions(): Boolean = neededPermissions.all { granted(it) }

    private fun requestPermission(result: MethodChannel.Result) {
        if (hasAllPermissions()) { result.success(true); return }
        pendingPermission = result
        ActivityCompat.requestPermissions(this, neededPermissions, 4711)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 4711) {
            pendingPermission?.success(hasPermission())
            pendingPermission = null
        }
    }

    @SuppressLint("MissingPermission")
    private fun bonded(result: MethodChannel.Result) {
        val a = adapter
        if (a == null) { result.error("unsupported", "This device has no Bluetooth", null); return }
        if (!hasPermission()) { result.error("permission", "Bluetooth permission not granted", null); return }
        if (!a.isEnabled) { result.error("off", "Bluetooth is turned off", null); return }
        result.success(a.bondedDevices.map { mapOf("name" to (it.name ?: ""), "address" to it.address) })
    }

    @SuppressLint("MissingPermission")
    private fun startDiscovery(events: EventChannel.EventSink?) {
        val a = adapter
        if (events == null) return
        if (a == null) { events.error("unsupported", "This device has no Bluetooth", null); return }
        if (!hasAllPermissions()) { events.error("permission", "Bluetooth permission not granted", null); return }
        if (!a.isEnabled) { events.error("off", "Bluetooth is turned off", null); return }
        stopDiscovery()
        discoverySink = events
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                when (intent.action) {
                    BluetoothDevice.ACTION_FOUND -> {
                        val d: BluetoothDevice? = if (Build.VERSION.SDK_INT >= 33)
                            intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
                        else @Suppress("DEPRECATION") intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
                        if (d == null) return
                        // Classic or dual-mode only; BLE adapters have their own search.
                        if (d.type == BluetoothDevice.DEVICE_TYPE_LE) return
                        val rssi = intent.getShortExtra(BluetoothDevice.EXTRA_RSSI, Short.MIN_VALUE)
                        discoverySink?.success(mapOf(
                            "address" to d.address,
                            "name" to (d.name ?: ""),
                            "paired" to (d.bondState == BluetoothDevice.BOND_BONDED),
                            "rssi" to (if (rssi == Short.MIN_VALUE) null else rssi.toInt()),
                        ))
                    }
                    BluetoothAdapter.ACTION_DISCOVERY_FINISHED -> {
                        discoverySink?.endOfStream()
                        stopDiscovery()
                    }
                }
            }
        }
        discoveryReceiver = receiver
        val filter = IntentFilter().apply {
            addAction(BluetoothDevice.ACTION_FOUND)
            addAction(BluetoothAdapter.ACTION_DISCOVERY_FINISHED)
        }
        ContextCompat.registerReceiver(this, receiver, filter, ContextCompat.RECEIVER_NOT_EXPORTED)
        if (!a.startDiscovery()) {
            events.error("discovery", "Could not start the Bluetooth search", null)
            stopDiscovery()
        }
    }

    @SuppressLint("MissingPermission")
    private fun stopDiscovery() {
        discoveryReceiver?.let { try { unregisterReceiver(it) } catch (_: Exception) {} }
        discoveryReceiver = null
        discoverySink = null
        try { if (hasAllPermissions()) adapter?.cancelDiscovery() } catch (_: SecurityException) {}
    }

    @SuppressLint("MissingPermission")
    private fun connect(address: String, result: MethodChannel.Result) {
        val a = adapter
        if (a == null || !a.isEnabled) { result.error("off", "Bluetooth is turned off", null); return }
        if (!hasPermission()) { result.error("permission", "Bluetooth permission not granted", null); return }
        closeSocket()
        io.execute {
            try {
                a.cancelDiscovery() // discovery slows connecting down a lot
                val device = a.getRemoteDevice(address)
                val s = openSocket(device)
                socket = s
                main.post { result.success(null) }
                readLoop(s)
            } catch (e: Exception) {
                main.post { result.error("connect", e.message ?: "Cannot connect", null) }
            }
        }
    }

    /**
     * Paired: secure SPP, insecure SPP, raw channel 1 (some clones).
     * Not paired: insecure first, so no pairing is needed; secure (which may
     * show Android's pairing prompt) only as the last resort.
     */
    @SuppressLint("MissingPermission")
    private fun openSocket(device: BluetoothDevice): BluetoothSocket {
        val secure: () -> BluetoothSocket = { device.createRfcommSocketToServiceRecord(spp) }
        val insecure: () -> BluetoothSocket = { device.createInsecureRfcommSocketToServiceRecord(spp) }
        val insecureCh1: () -> BluetoothSocket = {
            device.javaClass.getMethod("createInsecureRfcommSocket", Int::class.javaPrimitiveType)
                .invoke(device, 1) as BluetoothSocket
        }
        val secureCh1: () -> BluetoothSocket = {
            device.javaClass.getMethod("createRfcommSocket", Int::class.javaPrimitiveType)
                .invoke(device, 1) as BluetoothSocket
        }
        val attempts = if (device.bondState == BluetoothDevice.BOND_BONDED)
            listOf(secure, insecure, secureCh1)
        else
            listOf(insecure, insecureCh1, secure)
        var last: Exception? = null
        for (make in attempts) {
            var s: BluetoothSocket? = null
            try {
                s = make()
                s.connect()
                return s
            } catch (e: Exception) {
                last = e
                try { s?.close() } catch (_: IOException) {}
            }
        }
        throw last ?: IOException("Cannot connect")
    }

    private fun readLoop(s: BluetoothSocket) {
        val buffer = ByteArray(1024)
        try {
            val input = s.inputStream
            while (true) {
                val n = input.read(buffer)
                if (n < 0) break
                if (n > 0) {
                    val chunk = buffer.copyOf(n)
                    main.post { sink?.success(chunk) }
                }
            }
        } catch (_: IOException) {
            // link dropped or closed
        }
        if (socket === s) {
            socket = null
            main.post { sink?.endOfStream() }
        }
    }

    private fun write(data: ByteArray, result: MethodChannel.Result) {
        val s = socket
        if (s == null) { result.error("closed", "Not connected", null); return }
        io.execute {
            try {
                s.outputStream.write(data)
                s.outputStream.flush()
                main.post { result.success(null) }
            } catch (e: IOException) {
                main.post { result.error("write", e.message ?: "Write failed", null) }
            }
        }
    }

    private fun closeSocket() {
        val s = socket
        socket = null
        try { s?.close() } catch (_: IOException) {}
    }

    override fun onDestroy() {
        stopDiscovery()
        closeSocket()
        io.shutdownNow()
        super.onDestroy()
    }
}
