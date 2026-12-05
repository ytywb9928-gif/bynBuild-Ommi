import 'dart:convert';

import 'cloud.dart';
import 'core.dart';
import 'sdk.dart';

/// مسار ملفات الويب التي يولّدها الذكاء الاصطناعي داخل مشروع أندرويد.
const String kWww = 'app/src/main/assets/www';

String _xml(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;').replaceAll("'", '&apos;');

/// كل ملفات المشروع (أندرويد + طبقة الخادم) ما عدا ملفات الويب الثلاثة.
Map<String, String> projectFiles(Project p, {bool customIcon = false}) {
  final color = RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(p.color) ? p.color : '#7c5cff';
  final game = p.kind == 'game';
  final orient = p.orientation == 'portrait' ? 'portrait' : (p.orientation == 'landscape' ? 'sensorLandscape' : 'unspecified');
  String sub(String s) => s
      .replaceAll('__APPID__', p.appId)
      .replaceAll('__COLOR__', color)
      .replaceAll('__SCHEME__', authScheme(p))
      .replaceAll('__GAME__', game ? 'true' : 'false')
      .replaceAll('__ORIENT__', orient)
      .replaceAll('__ICON__', customIcon ? 'ic_user' : 'ic_launcher')
      .replaceAll('__NAME__', _xml(p.name.isEmpty ? 'App' : p.name).replaceAll('@', r'\@').replaceAll('?', r'\?'));
  return {
    'settings.gradle': _settings,
    'build.gradle': _rootGradle,
    'gradle.properties': _props,
    'app/build.gradle': sub(_appGradle),
    'app/src/main/AndroidManifest.xml': sub(_manifest),
    'app/src/main/java/com/forge/webapp/MainActivity.kt': sub(_activity),
    'app/src/main/res/drawable/ic_launcher.xml': sub(_icon),
    '$kWww/backend.js': backendFor(p),
    '$kWww/sdk.js': sdkFor(p),
    'server/server.js': kServerJs,
    'server/test.js': kServerTest,
    'server/package.json': kServerPkg,
    'server/Dockerfile': kServerDocker,
    'server/README.md': kServerReadme,
    'appforge-spec.json': jsonEncode({'name': p.name, 'kind': p.kind, 'color': color, 'orientation': p.orientation, 'engine': p.engine, 'idea': p.history.join('\n')}),
    '.github/workflows/build.yml': _workflow,
    '.gitignore': 'build/\n.gradle/\nlocal.properties\n*.apk\nserver/data/\n',
    'README.md': '# ${p.name}\n\nBuilt by AppForge. Web files: `$kWww`. Backend: `server/`.\n',
  };
}

String backendFor(Project p) => kBackendJs.replaceAll('__NS__', p.id);

const String _settings = r'''
pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}
rootProject.name = "WebApp"
include ':app'
''';

const String _rootGradle = r'''
plugins {
    id 'com.android.application' version '8.5.2' apply false
    id 'org.jetbrains.kotlin.android' version '1.9.24' apply false
}
''';

const String _props = r'''
org.gradle.jvmargs=-Xmx2048m -Dfile.encoding=UTF-8
android.useAndroidX=true
android.nonTransitiveRClass=true
kotlin.code.style=official
''';

const String _appGradle = r'''
plugins {
    id 'com.android.application'
    id 'org.jetbrains.kotlin.android'
}

android {
    namespace 'com.forge.webapp'
    compileSdk 34

    defaultConfig {
        applicationId '__APPID__'
        minSdk 24
        targetSdk 34
        versionCode Integer.parseInt(System.getenv('GITHUB_RUN_NUMBER') ?: '1')
        versionName '1.0'
    }

    signingConfigs {
        release {
            storeFile file('../keystore/app.keystore')
            storePassword 'android'
            keyAlias 'appkey'
            keyPassword 'android'
        }
    }

    buildTypes {
        release {
            signingConfig signingConfigs.release
            minifyEnabled false
        }
    }

    compileOptions {
        sourceCompatibility JavaVersion.VERSION_17
        targetCompatibility JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = '17'
    }
    lint {
        checkReleaseBuilds = false
        abortOnError = false
    }
}
''';

const String _manifest = r'''
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-permission android:name="android.permission.VIBRATE"/>
    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>
    <application
        android:label="__NAME__"
        android:icon="@drawable/__ICON__"
        android:usesCleartextTraffic="true"
        android:allowBackup="true"
        android:supportsRtl="true"
        android:theme="@android:style/Theme.DeviceDefault.NoActionBar">
        <activity
            android:name=".MainActivity"
            android:exported="true"
            android:launchMode="singleTask"
            android:screenOrientation="__ORIENT__"
            android:configChanges="orientation|screenSize|keyboardHidden|screenLayout|smallestScreenSize|uiMode|density|layoutDirection">
            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>
                <category android:name="android.intent.category.LAUNCHER"/>
            </intent-filter>
            <intent-filter>
                <action android:name="android.intent.action.VIEW"/>
                <category android:name="android.intent.category.DEFAULT"/>
                <category android:name="android.intent.category.BROWSABLE"/>
                <data android:scheme="__SCHEME__"/>
            </intent-filter>
        </activity>
    </application>
</manifest>
''';

const String _activity = r'''
package com.forge.webapp

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.VibrationEffect
import android.os.Vibrator
import android.view.View
import android.view.WindowManager
import android.webkit.JavascriptInterface
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebView
import android.webkit.WebViewClient

class MainActivity : Activity() {
    private lateinit var web: WebView
    private var chooser: ValueCallback<Array<Uri>>? = null

    inner class Bridge {
        @JavascriptInterface
        fun open(url: String) {
            if (!url.startsWith("https://")) return
            try {
                startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
            } catch (e: Exception) {
            }
        }

        @JavascriptInterface
        fun vibrate(ms: Int) {
            try {
                val v = getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
                if (Build.VERSION.SDK_INT >= 26) {
                    v.vibrate(VibrationEffect.createOneShot(ms.toLong(), VibrationEffect.DEFAULT_AMPLITUDE))
                } else {
                    @Suppress("DEPRECATION")
                    v.vibrate(ms.toLong())
                }
            } catch (e: Exception) {
            }
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val game = __GAME__
        try {
            window.statusBarColor = Color.parseColor("__COLOR__")
        } catch (e: Exception) {
        }
        if (game) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            @Suppress("DEPRECATION")
            window.decorView.systemUiVisibility = (View.SYSTEM_UI_FLAG_FULLSCREEN
                or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                or View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
                or View.SYSTEM_UI_FLAG_LAYOUT_STABLE)
        }
        web = WebView(this)
        web.setBackgroundColor(Color.parseColor("__COLOR__"))
        web.overScrollMode = View.OVER_SCROLL_NEVER
        setContentView(web)
        val s = web.settings
        s.javaScriptEnabled = true
        s.domStorageEnabled = true
        s.allowFileAccess = true
        s.mediaPlaybackRequiresUserGesture = false
        s.setSupportZoom(false)
        s.builtInZoomControls = false
        web.addJavascriptInterface(Bridge(), "Android")
        web.webViewClient = object : WebViewClient() {
            override fun onPageFinished(view: WebView?, url: String?) {
                deliver()
            }
        }
        web.webChromeClient = object : WebChromeClient() {
            override fun onShowFileChooser(view: WebView?, callback: ValueCallback<Array<Uri>>?, params: FileChooserParams?): Boolean {
                chooser?.onReceiveValue(null)
                chooser = callback
                return try {
                    val intent = params!!.createIntent()
                    val types = params.acceptTypes.flatMap { it.split(",") }.map { it.trim() }.filter { it.contains("/") }
                    if (types.size > 1) {
                        intent.type = "*/*"
                        intent.putExtra(Intent.EXTRA_MIME_TYPES, types.toTypedArray())
                    }
                    startActivityForResult(intent, 7)
                    true
                } catch (e: Exception) {
                    chooser = null
                    false
                }
            }
        }
        web.loadUrl("file:///android_asset/www/index.html")
    }

    private fun deliver() {
        val data = intent?.data ?: return
        if (data.scheme != "__SCHEME__") return
        web.evaluateJavascript("window.AF&&AF.auth._link(" + org.json.JSONObject.quote(data.toString()) + ")", null)
        intent.data = null
    }

    override fun onNewIntent(newIntent: Intent) {
        super.onNewIntent(newIntent)
        intent = newIntent
        deliver()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 7) {
            chooser?.onReceiveValue(WebChromeClient.FileChooserParams.parseResult(resultCode, data))
            chooser = null
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        if (web.canGoBack()) web.goBack() else super.onBackPressed()
    }

    override fun onPause() {
        super.onPause()
        web.onPause()
    }

    override fun onResume() {
        super.onResume()
        web.onResume()
    }

    override fun onDestroy() {
        web.destroy()
        super.onDestroy()
    }
}
''';

const String _icon = r'''
<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <path
        android:fillColor="__COLOR__"
        android:pathData="M0,0h108v108h-108z"/>
    <path
        android:fillColor="#FFFFFF"
        android:pathData="M54,24 L63,45 L86,48 L69,63 L74,86 L54,74 L34,86 L39,63 L22,48 L45,45 Z"/>
</vector>
''';

const String _workflow = r'''
name: Build APK
on:
  push:
  workflow_dispatch:
permissions:
  contents: write
jobs:
  build:
    runs-on: ubuntu-latest
    timeout-minutes: 30
    steps:
      - name: Checkout
        uses: actions/checkout@v4
      - name: Java
        uses: actions/setup-java@v4
        with:
          distribution: temurin
          java-version: '17'
      - name: Gradle
        uses: gradle/actions/setup-gradle@v4
        with:
          gradle-version: '8.9'
      - name: Self-check and auto-heal
        run: |
          W=app/src/main/assets/www
          check() { for f in $W/*.js; do node --check "$f" || return 1; done; }
          rm -f healed.txt
          if ! check; then
            [ -d fallback ] || exit 1
            cp fallback/* $W/
            check
            echo healed > healed.txt
          fi
          node server/test.js
      - name: Signing key
        run: |
          if [ ! -f keystore/app.keystore ]; then
            mkdir -p keystore
            keytool -genkeypair -keystore keystore/app.keystore -storepass android -keypass android -alias appkey -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=App,O=AppForge,C=US"
            git config user.name "appforge-bot"
            git config user.email "appforge-bot@users.noreply.github.com"
            git add keystore/app.keystore
            git commit -m "chore: signing key [skip ci]"
            git push || true
          fi
      - name: Build APK
        run: gradle assembleRelease --no-daemon --stacktrace
      - name: Copy APK
        run: cp app/build/outputs/apk/release/app-release.apk app.apk
      - name: Upload APK
        uses: actions/upload-artifact@v4
        with:
          name: app-apk
          path: app.apk
      - name: Publish release
        env:
          GH_TOKEN: ${{ github.token }}
        run: |
          gh release create "build-${{ github.run_number }}" app.apk -R "$GITHUB_REPOSITORY" --target "$GITHUB_SHA" --title "Build ${{ github.run_number }}" --notes "APK built by AppForge $(cat healed.txt 2>/dev/null)"
''';
