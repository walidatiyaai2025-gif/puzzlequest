package com.puzzlequest50sols.com

import android.Manifest
import android.app.Notification
import android.os.Bundle
import com.facebook.FacebookSdk
import com.facebook.appevents.AppEventsLogger
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.WallpaperManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.SoundPool
import android.net.Uri
import java.net.HttpURLConnection
import java.net.URL
import java.io.ByteArrayOutputStream
import java.io.File
import java.security.MessageDigest
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val pushChannelId = "puzzlequest_adventure_v2"
    private val notificationPermissionCode = 5187
    private var notificationSequence = 0

    private fun ensurePushChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val channel = NotificationChannel(
                pushChannelId, "PuzzleQuest notifications",
                NotificationManager.IMPORTANCE_HIGH
            )
            channel.description = "Opted-in PuzzleQuest worlds, gameplay news and rewards"
            val sound=Uri.parse("android.resource://"+packageName+"/"+R.raw.puzzlequest_chime)
            val attrs=AudioAttributes.Builder().setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .setUsage(AudioAttributes.USAGE_NOTIFICATION).build()
            channel.setSound(sound,attrs)
            manager.createNotificationChannel(channel)
        }
    }

    // Small icons must be monochrome Android status icons. Full-colour
    // official game branding is provided by the launcher icon as large icon.
    private fun loadWorldPicture(url:String?):Bitmap?{
        if(url.isNullOrBlank()||url.length>2048)return null
        val uri=Uri.parse(url)
        if(uri.scheme!="https"||uri.host!="puzzlequest.50sols.com"||
            uri.port!=-1||!(uri.encodedPath?.startsWith("/studio-media/")==true ||
                uri.encodedPath?.startsWith("/bundled-art/")==true)||
            !uri.userInfo.isNullOrEmpty())return null
        // Published media URLs are immutable UUID paths. Use a private disk
        // cache: repeated foreground pushes never re-download unchanged art.
        val key=MessageDigest.getInstance("SHA-256").digest(url.toByteArray())
            .joinToString("") { "%02x".format(it) }
        val dir=File(cacheDir,"puzzlequest_push_images")
        val cached=File(dir,key+".img")
        if(cached.isFile&&cached.length() in 1..1_500_000){
            BitmapFactory.decodeFile(cached.path)?.let {
                cached.setLastModified(System.currentTimeMillis())
                return it
            }
            cached.delete()
        }
        var connection:HttpURLConnection?=null
        return try{
            connection=(URL(url).openConnection() as HttpURLConnection).apply{
                instanceFollowRedirects=false
                connectTimeout=3000;readTimeout=3000
                setRequestProperty("Accept","image/png,image/jpeg,image/webp")
            }
            if(connection.responseCode!=200||connection.contentLengthLong>1_500_000)return null
            val out=ByteArrayOutputStream()
            connection.inputStream.use{input->
                val buffer=ByteArray(8192)
                while(true){
                    val read=input.read(buffer)
                    if(read<0)break
                    if(out.size()+read>1_500_000)return null
                    out.write(buffer,0,read)
                }
            }
            val bytes=out.toByteArray()
            val bounds=BitmapFactory.Options().apply{inJustDecodeBounds=true}
            BitmapFactory.decodeByteArray(bytes,0,bytes.size,bounds)
            if(bounds.outWidth<=0||bounds.outHeight<=0||
                bounds.outWidth.toLong()*bounds.outHeight.toLong()>12_000_000)return null
            val image=BitmapFactory.decodeByteArray(bytes,0,bytes.size)?:return null
            dir.mkdirs()
            val temp=File(dir,key+".partial")
            temp.writeBytes(bytes)
            if(!temp.renameTo(cached))temp.delete()
            // 24MB limit; oldest images evicted first, active image preserved.
            val files=dir.listFiles()?.filter{it.isFile&&it.extension=="img"}
                ?.sortedBy{it.lastModified()}?:emptyList()
            var total=files.sumOf{it.length()}
            for(file in files){
                if(total<=24L*1024*1024)break
                if(file==cached)continue
                val size=file.length()
                if(file.delete())total-=size
            }
            image
        }catch(_:Exception){null}finally{connection?.disconnect()}
    }
    private fun showForegroundNotification(title:String,body:String,photo:Bitmap?):Boolean{
        val manager=getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if(!notificationsEnabled())return false
        val intent=Intent(this,MainActivity::class.java).apply{
            flags=Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val requestCode=(++notificationSequence) and 0x7fffffff
        val pending=PendingIntent.getActivity(this,requestCode,intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val builder=if(Build.VERSION.SDK_INT>=Build.VERSION_CODES.O)
            Notification.Builder(this,pushChannelId) else Notification.Builder(this)
        builder.setSmallIcon(R.drawable.ic_stat_puzzlequest)
            .setLargeIcon(BitmapFactory.decodeResource(resources,R.mipmap.ic_launcher))
            .setContentTitle(title).setContentText(body)
            .setStyle(if(photo!=null)Notification.BigPictureStyle().bigPicture(photo)
                else Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true).setContentIntent(pending)
            .setCategory(Notification.CATEGORY_MESSAGE)
        if(Build.VERSION.SDK_INT<Build.VERSION_CODES.O){
            builder.setPriority(Notification.PRIORITY_HIGH)
            builder.setSound(Uri.parse("android.resource://"+packageName+"/"+R.raw.puzzlequest_chime))
        }
        manager.notify(requestCode,builder.build())
        return true
    }
    private var pendingNotificationResult: MethodChannel.Result? = null

    private fun notificationsEnabled(): Boolean {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (!manager.areNotificationsEnabled()) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            manager.getNotificationChannel(pushChannelId)?.importance == NotificationManager.IMPORTANCE_NONE)
            return false
        return true
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == notificationPermissionCode) {
            pendingNotificationResult?.success(
                grantResults.isNotEmpty() &&
                    grantResults[0] == PackageManager.PERMISSION_GRANTED &&
                    notificationsEnabled()
            )
            pendingNotificationResult = null
        }
    }

    private var friendsLinkChannel: MethodChannel? = null

    // ---- Wave-3 original music/SFX (puzzlequest/audio) ----
    // First-party channel instead of a third-party audio plugin: music via
    // MediaPlayer (looping), one-shot effects via SoundPool. Bundled WAV
    // assets are copied once to cacheDir because Flutter assets inside the
    // APK may be compressed and cannot always be opened by file descriptor.
    // USAGE_GAME on the media stream: the hardware ringer/silent switch
    // does not mute media volume on Android (platform norm for games);
    // in-app music/SFX mutes and volumes are the player's control.
    private var musicPlayer: MediaPlayer? = null
    private var musicAsset: String? = null
    private var musicVolume: Float = 0.7f
    private var focusDuck: Float = 1.0f
    private var soundPool: SoundPool? = null
    private val sfxIds = HashMap<String, Int>()
    private val sfxReady = HashSet<Int>()
    private val sfxPending = HashMap<Int, Float>()
    private var audioFocusRequest: AudioFocusRequest? = null

    private fun cachedAssetFile(asset: String): File? {
        // Only our bundled sounds; never an arbitrary path from Dart.
        if (!asset.startsWith("assets/sounds/") || asset.contains("..")) return null
        val dir = File(cacheDir, "puzzlequest_audio")
        val file = File(dir, asset.substringAfterLast('/'))
        if (file.isFile && file.length() > 0) return file
        return try {
            dir.mkdirs()
            assets.open("flutter_assets/" + asset).use { input ->
                val temp = File(dir, file.name + ".partial")
                temp.outputStream().use { input.copyTo(it) }
                if (!temp.renameTo(file)) temp.delete()
            }
            if (file.isFile && file.length() > 0) file else null
        } catch (_: Exception) { null }
    }

    private fun applyMusicVolume() {
        val v = (musicVolume * focusDuck).coerceIn(0f, 1f)
        try { musicPlayer?.setVolume(v, v) } catch (_: Exception) {}
    }

    private fun requestAudioFocus() {
        val manager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_GAME)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build()
        val listener = AudioManager.OnAudioFocusChangeListener { change ->
            when (change) {
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                    focusDuck = 0.2f; applyMusicVolume()
                }
                AudioManager.AUDIOFOCUS_LOSS,
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                    try { musicPlayer?.pause() } catch (_: Exception) {}
                }
                AudioManager.AUDIOFOCUS_GAIN -> {
                    focusDuck = 1.0f; applyMusicVolume()
                    // Dart re-syncs on foreground/settings; only resume a
                    // player Dart still wants audible (volume > 0).
                    if (musicVolume > 0f) {
                        try { musicPlayer?.start() } catch (_: Exception) {}
                    }
                }
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(attrs)
                .setOnAudioFocusChangeListener(listener).build()
            audioFocusRequest = request
            manager.requestAudioFocus(request)
        } else {
            @Suppress("DEPRECATION")
            manager.requestAudioFocus(listener, AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN)
        }
    }

    private fun playMusic(asset: String, volume: Float, loop: Boolean): Boolean {
        val file = cachedAssetFile(asset) ?: return false
        musicVolume = volume.coerceIn(0f, 1f)
        try {
            val existing = musicPlayer
            if (existing != null && musicAsset == asset) {
                existing.isLooping = loop
                applyMusicVolume()
                if (!existing.isPlaying) existing.start() // resume position
                return true
            }
            existing?.release()
            requestAudioFocus()
            val player = MediaPlayer()
            player.setAudioAttributes(AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
            player.setDataSource(file.path)
            player.isLooping = loop
            player.prepare()
            musicPlayer = player
            musicAsset = asset
            applyMusicVolume()
            player.start()
            return true
        } catch (_: Exception) {
            try { musicPlayer?.release() } catch (_: Exception) {}
            musicPlayer = null; musicAsset = null
            return false
        }
    }

    private fun ensureSoundPool(): SoundPool {
        soundPool?.let { return it }
        val pool = SoundPool.Builder().setMaxStreams(8)
            .setAudioAttributes(AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()).build()
        pool.setOnLoadCompleteListener { _, sampleId, status ->
            if (status == 0) {
                sfxReady.add(sampleId)
                sfxPending.remove(sampleId)?.let { v ->
                    pool.play(sampleId, v, v, 1, 0, 1.0f)
                }
            }
        }
        soundPool = pool
        return pool
    }

    private fun playSfx(asset: String, volume: Float): Boolean {
        val v = volume.coerceIn(0f, 1f)
        if (v <= 0f) return true
        val pool = ensureSoundPool()
        val id = sfxIds[asset] ?: run {
            val file = cachedAssetFile(asset) ?: return false
            val loaded = pool.load(file.path, 1)
            if (loaded == 0) return false
            sfxIds[asset] = loaded
            loaded
        }
        if (sfxReady.contains(id)) pool.play(id, v, v, 1, 0, 1.0f)
        else sfxPending[id] = v // plays as soon as the sample loads
        return true
    }

    override fun onDestroy() {
        try { musicPlayer?.release() } catch (_: Exception) {}
        musicPlayer = null
        try { soundPool?.release() } catch (_: Exception) {}
        soundPool = null
        super.onDestroy()
    }

    private fun incomingFriendId(from: Intent?): String? {
        val uri = from?.data ?: return null
        if (uri.scheme != "puzzlequest" || uri.host != "friend") return null
        val segments = uri.pathSegments
        if (segments.size != 1) return null
        val candidate = segments[0]
        return if (Regex("^[0-9]{10}$").matches(candidate)) candidate else null
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        incomingFriendId(intent)?.let { friendsLinkChannel?.invokeMethod("friendInvite", it) }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ensurePushChannel()
        friendsLinkChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
            "puzzlequest/friend_invites")
        friendsLinkChannel?.setMethodCallHandler { call, result ->
            if (call.method == "initialInvite") result.success(incomingFriendId(intent))
            else result.notImplemented()
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "puzzlequest/audio")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "playMusic" -> result.success(playMusic(
                            call.argument<String>("asset") ?: "",
                            (call.argument<Double>("volume") ?: 0.7).toFloat(),
                            call.argument<Boolean>("loop") ?: true))
                        "setMusicVolume" -> {
                            musicVolume = (call.argument<Double>("volume") ?: 0.7)
                                .toFloat().coerceIn(0f, 1f)
                            applyMusicVolume()
                            result.success(true)
                        }
                        "pauseMusic" -> {
                            try { musicPlayer?.pause() } catch (_: Exception) {}
                            result.success(true)
                        }
                        "playSfx" -> result.success(playSfx(
                            call.argument<String>("asset") ?: "",
                            (call.argument<Double>("volume") ?: 0.9).toFloat()))
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    result.success(false)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "puzzlequest/meta_events")
            .setMethodCallHandler { call, result ->
                if (call.method != "levelCompleted") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (!resources.getBoolean(R.bool.pq_meta_events_enabled) ||
                    !FacebookSdk.isInitialized()) {
                    result.success(false)
                    return@setMethodCallHandler
                }
                try {
                    val levelCode = call.argument<String>("level_code") ?: ""
                    val worldId = call.argument<String>("world_id") ?: ""
                    val stars = call.argument<Int>("stars") ?: 0
                    val safe = Regex("^[a-zA-Z0-9_-]{1,64}$")
                    if (!safe.matches(levelCode) || !safe.matches(worldId) ||
                        stars !in 1..3) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    val parameters = Bundle().apply {
                        putString("world_id", worldId)
                        putString("level_code", levelCode)
                        putInt("stars", stars)
                    }
                    // No player ID, account data or wallet amounts are sent.
                    AppEventsLogger.newLogger(applicationContext)
                        .logEvent("pq_level_completed", parameters)
                    result.success(true)
                } catch (_: Exception) {
                    result.success(false)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "puzzlequest/notifications")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(notificationsEnabled())
                    "showForeground" -> {
                        val title = call.argument<String>("title")?.take(100) ?: ""
                        val body = call.argument<String>("body")?.take(300) ?: ""
                        val imageUrl = call.argument<String>("image_url")
                        if ((title.isBlank() && body.isBlank()) || !notificationsEnabled()) {
                            result.success(false)
                        } else {
                            Thread {
                                val photo=loadWorldPicture(imageUrl)
                                runOnUiThread{
                                    try{result.success(showForegroundNotification(title,body,photo))}
                                    catch(_:SecurityException){result.success(false)}
                                }
                            }.start()
                        }
                    }
                    "request" -> {
                        if (Build.VERSION.SDK_INT < 33 || notificationsEnabled()) {
                            result.success(notificationsEnabled())
                        } else if (pendingNotificationResult != null) {
                            result.error("PERMISSION_BUSY", "Permission request is already in progress", null)
                        } else {
                            pendingNotificationResult = result
                            requestPermissions(
                                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                notificationPermissionCode
                            )
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "puzzlequest/wallpaper")
            .setMethodCallHandler { call, result ->
                if (call.method != "setWallpaper") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val bytes = call.argument<ByteArray>("png")
                val target = call.argument<String>("target")
                if (bytes == null || bytes.isEmpty() || bytes.size > 20 * 1024 * 1024 ||
                    target !in listOf("home", "lock", "both")) {
                    result.error("INVALID_WALLPAPER", "Invalid wallpaper image or target", null)
                    return@setMethodCallHandler
                }
                Thread {
                    try {
                        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
                        require(bounds.outWidth > 0 && bounds.outHeight > 0 &&
                            bounds.outWidth.toLong() * bounds.outHeight.toLong() <= 12_000_000) {
                            "Invalid wallpaper dimensions"
                        }
                        val manager = WallpaperManager.getInstance(applicationContext)
                        check(manager.isWallpaperSupported && manager.isSetWallpaperAllowed) {
                            "Wallpaper changes are not supported on this device"
                        }
                        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                            ?: throw IllegalArgumentException("Invalid image")
                        try {
                          if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                            val flags = when (target) {
                                "home" -> WallpaperManager.FLAG_SYSTEM
                                "lock" -> WallpaperManager.FLAG_LOCK
                                else -> WallpaperManager.FLAG_SYSTEM or WallpaperManager.FLAG_LOCK
                            }
                            manager.setBitmap(bitmap, null, true, flags)
                          } else {
                            manager.setBitmap(bitmap)
                          }
                        } finally { bitmap.recycle() }
                        runOnUiThread { result.success(true) }
                    } catch (error: Exception) {
                        runOnUiThread { result.error("WALLPAPER_FAILED", error.message, null) }
                    }
                }.start()
            }
    }
}
