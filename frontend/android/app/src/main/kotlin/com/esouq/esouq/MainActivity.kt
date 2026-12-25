package com.esouq.esouq

import android.Manifest
import android.annotation.SuppressLint
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Geocoder
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val PERMISSIONS_CHANNEL = "com.esouq.esouq/permissions"
        private const val PLATFORM_CHANNEL = "com.esouq.esouq/platform"
        private const val NOTIFICATION_CHANNEL_ID = "esouq_orders_high"
        private const val NOTIFICATION_CHANNEL_NAME = "Order & Delivery Updates"
        private const val NOTIFICATION_CHANNEL_DESCRIPTION =
            "Alerts for order confirmations, status updates, and deliveries."
        private const val REQUEST_CODE_POST_NOTIFICATIONS = 1001
        private const val REQUEST_CODE_LOCATION = 1002
        private const val PREFS_NAME = "esouq_permissions_prefs"
        private const val KEY_NOTIF_PROMPTED = "notif_permission_prompted"
        private const val KEY_LOCATION_PROMPTED = "location_permission_prompted"
    }

    private var pendingNotificationResult: MethodChannel.Result? = null
    private var pendingLocationPermissionResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ensureNotificationChannel()
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return
        if (manager.getNotificationChannel(NOTIFICATION_CHANNEL_ID) != null) {
            return
        }
        val channel = NotificationChannel(
            NOTIFICATION_CHANNEL_ID,
            NOTIFICATION_CHANNEL_NAME,
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = NOTIFICATION_CHANNEL_DESCRIPTION
            enableVibration(true)
            enableLights(true)
        }
        manager.createNotificationChannel(channel)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ensureNotificationChannel()

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            PERMISSIONS_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "getNotificationPermissionStatus" -> {
                    result.success(getNotificationPermissionStatus())
                }
                "requestNotificationPermission" -> {
                    requestNotificationPermission(result)
                }
                "openNotificationSettings" -> {
                    result.success(openNotificationSettings())
                }
                "getLocationPermissionStatus" -> {
                    result.success(getLocationPermissionStatus())
                }
                "requestLocationPermission" -> {
                    requestLocationPermission(result)
                }
                "getCurrentLocation" -> {
                    getCurrentLocation(result)
                }
                "reverseGeocode" -> {
                    val lat = call.argument<Double>("lat")
                    val lng = call.argument<Double>("lng")
                    reverseGeocode(lat, lng, result)
                }
                "openAppSettings" -> {
                    result.success(openAppDetailsSettings())
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            PLATFORM_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "getAppCacheDir" -> {
                    result.success(cacheDir.absolutePath)
                }
                "openExternalUrl" -> {
                    val url = call.argument<String>("url")
                    result.success(openExternalUrl(url))
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun getNotificationPermissionStatus(): String {
        val notificationsEnabled =
            NotificationManagerCompat.from(this).areNotificationsEnabled()

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            return if (notificationsEnabled) "granted" else "permanentlyDenied"
        }

        val permissionGranted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.POST_NOTIFICATIONS,
        ) == PackageManager.PERMISSION_GRANTED

        if (permissionGranted) {
            return if (notificationsEnabled) "granted" else "permanentlyDenied"
        }

        val shouldShowRationale = ActivityCompat.shouldShowRequestPermissionRationale(
            this,
            Manifest.permission.POST_NOTIFICATIONS,
        )
        if (shouldShowRationale) {
            return "denied"
        }

        val wasPrompted = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getBoolean(KEY_NOTIF_PROMPTED, false)
        return if (wasPrompted) "permanentlyDenied" else "denied"
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        val notificationsEnabled =
            NotificationManagerCompat.from(this).areNotificationsEnabled()

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(if (notificationsEnabled) "granted" else "permanentlyDenied")
            return
        }

        if (ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(if (notificationsEnabled) "granted" else "permanentlyDenied")
            return
        }

        if (pendingNotificationResult != null) {
            result.error("IN_PROGRESS", "Notification permission request already active", null)
            return
        }

        getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_NOTIF_PROMPTED, true)
            .apply()

        pendingNotificationResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            REQUEST_CODE_POST_NOTIFICATIONS,
        )
    }

    private fun hasAnyLocationPermission(): Boolean {
        val fineGranted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_FINE_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED
        val coarseGranted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_COARSE_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED
        return fineGranted || coarseGranted
    }

    private fun getLocationPermissionStatus(): String {
        if (hasAnyLocationPermission()) {
            return "granted"
        }

        val shouldShowRationale = ActivityCompat.shouldShowRequestPermissionRationale(
            this,
            Manifest.permission.ACCESS_FINE_LOCATION,
        ) || ActivityCompat.shouldShowRequestPermissionRationale(
            this,
            Manifest.permission.ACCESS_COARSE_LOCATION,
        )
        if (shouldShowRationale) {
            return "denied"
        }

        val wasPrompted = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getBoolean(KEY_LOCATION_PROMPTED, false)
        return if (wasPrompted) "permanentlyDenied" else "denied"
    }

    private fun requestLocationPermission(result: MethodChannel.Result) {
        if (hasAnyLocationPermission()) {
            result.success("granted")
            return
        }

        if (pendingLocationPermissionResult != null) {
            result.error("IN_PROGRESS", "Location permission request already active", null)
            return
        }

        getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_LOCATION_PROMPTED, true)
            .apply()

        pendingLocationPermissionResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(
                Manifest.permission.ACCESS_FINE_LOCATION,
                Manifest.permission.ACCESS_COARSE_LOCATION,
            ),
            REQUEST_CODE_LOCATION,
        )
    }

    @SuppressLint("MissingPermission")
    private fun getCurrentLocation(result: MethodChannel.Result) {
        if (!hasAnyLocationPermission()) {
            result.error("PERMISSION_DENIED", "Location permission is not granted", null)
            return
        }

        val manager = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        if (manager == null) {
            result.error("UNAVAILABLE", "Location service is unavailable", null)
            return
        }

        val providers = listOf(
            LocationManager.GPS_PROVIDER,
            LocationManager.NETWORK_PROVIDER,
            LocationManager.PASSIVE_PROVIDER,
        )

        var bestLastKnown: Location? = null
        for (provider in providers) {
            val candidate = try {
                if (manager.isProviderEnabled(provider)) {
                    manager.getLastKnownLocation(provider)
                } else {
                    null
                }
            } catch (_: Exception) {
                null
            }
            if (candidate != null &&
                (bestLastKnown == null || candidate.time > bestLastKnown.time)
            ) {
                bestLastKnown = candidate
            }
        }

        val fiveMinutesAgo = System.currentTimeMillis() - 5 * 60 * 1000L
        if (bestLastKnown != null && bestLastKnown.time >= fiveMinutesAgo) {
            result.success(
                mapOf(
                    "lat" to bestLastKnown.latitude,
                    "lng" to bestLastKnown.longitude,
                ),
            )
            return
        }

        val activeProvider = listOf(
            LocationManager.GPS_PROVIDER,
            LocationManager.NETWORK_PROVIDER,
        ).firstOrNull {
            try {
                manager.isProviderEnabled(it)
            } catch (_: Exception) {
                false
            }
        }

        if (activeProvider == null) {
            if (bestLastKnown != null) {
                result.success(
                    mapOf(
                        "lat" to bestLastKnown.latitude,
                        "lng" to bestLastKnown.longitude,
                    ),
                )
            } else {
                result.error("LOCATION_DISABLED", "Device location services are disabled", null)
            }
            return
        }

        val handler = Handler(Looper.getMainLooper())
        var completed = false
        lateinit var listener: LocationListener
        val timeoutRunnable = Runnable {
            if (completed) return@Runnable
            completed = true
            try {
                manager.removeUpdates(listener)
            } catch (_: Exception) {}
            if (bestLastKnown != null) {
                result.success(
                    mapOf(
                        "lat" to bestLastKnown.latitude,
                        "lng" to bestLastKnown.longitude,
                    ),
                )
            } else {
                result.error("TIMEOUT", "Timed out obtaining device location", null)
            }
        }

        listener = object : LocationListener {
            override fun onLocationChanged(location: Location) {
                if (completed) return
                completed = true
                handler.removeCallbacks(timeoutRunnable)
                try {
                    manager.removeUpdates(this)
                } catch (_: Exception) {}
                result.success(
                    mapOf(
                        "lat" to location.latitude,
                        "lng" to location.longitude,
                    ),
                )
            }

            @Deprecated("Deprecated in Android API 29")
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
            override fun onProviderEnabled(provider: String) {}
            override fun onProviderDisabled(provider: String) {}
        }

        try {
            handler.postDelayed(timeoutRunnable, 4500L)
            @Suppress("DEPRECATION")
            manager.requestSingleUpdate(activeProvider, listener, Looper.getMainLooper())
        } catch (e: Exception) {
            if (!completed) {
                completed = true
                handler.removeCallbacks(timeoutRunnable)
                if (bestLastKnown != null) {
                    result.success(
                        mapOf(
                            "lat" to bestLastKnown.latitude,
                            "lng" to bestLastKnown.longitude,
                        ),
                    )
                } else {
                    result.error("LOCATION_ERROR", e.message ?: "Failed to read location", null)
                }
            }
        }
    }

    private fun reverseGeocode(lat: Double?, lng: Double?, result: MethodChannel.Result) {
        if (lat == null || lng == null || !Geocoder.isPresent()) {
            result.success(null)
            return
        }

        val mainHandler = Handler(Looper.getMainLooper())
        Executors.newSingleThreadExecutor().execute {
            try {
                val geocoder = Geocoder(this, Locale.getDefault())
                @Suppress("DEPRECATION")
                val addresses = geocoder.getFromLocation(lat, lng, 1)
                val first = addresses?.firstOrNull()
                if (first == null) {
                    mainHandler.post { result.success(null) }
                    return@execute
                }

                val houseOrBuilding = listOfNotNull(
                    first.subThoroughfare?.trim()?.takeIf { it.isNotEmpty() },
                    first.featureName?.trim()?.takeIf {
                        it.isNotEmpty() && it != first.thoroughfare && it != first.locality
                    },
                ).distinct().joinToString(", ").takeIf { it.isNotEmpty() }

                val street = listOfNotNull(
                    first.thoroughfare?.trim()?.takeIf { it.isNotEmpty() },
                    first.subLocality?.trim()?.takeIf { it.isNotEmpty() },
                ).distinct().joinToString(", ").takeIf { it.isNotEmpty() }

                val areaOrCity = listOfNotNull(
                    first.locality?.trim()?.takeIf { it.isNotEmpty() },
                    first.adminArea?.trim()?.takeIf {
                        it.isNotEmpty() && it != first.locality
                    },
                ).distinct().joinToString(", ").takeIf { it.isNotEmpty() }

                mainHandler.post {
                    result.success(
                        mapOf(
                            "houseOrBuilding" to houseOrBuilding,
                            "street" to street,
                            "areaOrCity" to areaOrCity,
                        ),
                    )
                }
            } catch (_: Exception) {
                mainHandler.post { result.success(null) }
            }
        }
    }

    private fun openNotificationSettings(): Boolean {
        return try {
            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                }
            } else {
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                    data = Uri.fromParts("package", packageName, null)
                }
            }
            startActivity(intent)
            true
        } catch (_: Exception) {
            openAppDetailsSettings()
        }
    }

    private fun openAppDetailsSettings(): Boolean {
        return try {
            startActivity(
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                    data = Uri.fromParts("package", packageName, null)
                },
            )
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun openExternalUrl(url: String?): Boolean {
        if (url.isNullOrBlank()) return false
        val parsed = Uri.parse(url.trim())
        val scheme = parsed.scheme?.lowercase()
        if (scheme != "http" && scheme != "https") return false
        return try {
            startActivity(Intent(Intent.ACTION_VIEW, parsed))
            true
        } catch (_: Exception) {
            false
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_CODE_POST_NOTIFICATIONS) {
            val pending = pendingNotificationResult
            pendingNotificationResult = null
            if (pending == null) return

            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            if (granted) {
                val notificationsEnabled =
                    NotificationManagerCompat.from(this).areNotificationsEnabled()
                pending.success(if (notificationsEnabled) "granted" else "permanentlyDenied")
                return
            }

            val shouldShowRationale =
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                    ActivityCompat.shouldShowRequestPermissionRationale(
                        this,
                        Manifest.permission.POST_NOTIFICATIONS,
                    )
            pending.success(if (shouldShowRationale) "denied" else "permanentlyDenied")
            return
        }

        if (requestCode == REQUEST_CODE_LOCATION) {
            val pending = pendingLocationPermissionResult
            pendingLocationPermissionResult = null
            if (pending == null) return

            val granted = grantResults.any { it == PackageManager.PERMISSION_GRANTED }
            if (granted) {
                pending.success("granted")
                return
            }

            val shouldShowRationale =
                ActivityCompat.shouldShowRequestPermissionRationale(
                    this,
                    Manifest.permission.ACCESS_FINE_LOCATION,
                ) || ActivityCompat.shouldShowRequestPermissionRationale(
                    this,
                    Manifest.permission.ACCESS_COARSE_LOCATION,
                )
            pending.success(if (shouldShowRationale) "denied" else "permanentlyDenied")
        }
    }
}
