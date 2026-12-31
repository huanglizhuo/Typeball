import java.io.File
import java.util.Properties

plugins {
    id("com.android.application")
}

val keystorePropertiesFile = rootProject.file("keystore.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.isFile) {
        keystorePropertiesFile.inputStream().use(::load)
    }
}

fun releaseSigningValue(propertyKey: String, envKey: String): String? =
    keystoreProperties.getProperty(propertyKey)?.takeIf { it.isNotBlank() }
        ?: System.getenv(envKey)?.takeIf { it.isNotBlank() }

val releaseStorePath = releaseSigningValue("storeFile", "TYPEBALL_KEYSTORE_PATH")
val releaseStorePassword = releaseSigningValue("storePassword", "TYPEBALL_STORE_PASSWORD")
val releaseKeyAlias = releaseSigningValue("keyAlias", "TYPEBALL_KEY_ALIAS")
val releaseKeyPassword = releaseSigningValue("keyPassword", "TYPEBALL_KEY_PASSWORD")
val releaseStoreFile = releaseStorePath?.let { path ->
    val raw = File(path)
    if (raw.isAbsolute) raw else rootProject.file(path)
}
val hasReleaseSigning = releaseStoreFile?.isFile == true &&
    !releaseStorePassword.isNullOrBlank() &&
    !releaseKeyAlias.isNullOrBlank() &&
    !releaseKeyPassword.isNullOrBlank()

android {
    namespace = "com.clothpath.typeball"
    compileSdk = 37
    ndkVersion = "28.2.13676358"

    defaultConfig {
        applicationId = "com.clothpath.typeball"
        minSdk = 26
        targetSdk = 36
        versionCode = 1
        versionName = "0.1.0"
        testInstrumentationRunner = "com.clothpath.typeball.ChineseTestRunner"
        ndk { abiFilters += "arm64-v8a" }
        externalNativeBuild { cmake { arguments += "-DANDROID_STL=c++_static" } }
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = releaseStoreFile
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            if (hasReleaseSigning) {
                signingConfig = signingConfigs.getByName("release")
            } else {
                logger.warn("Typeball: release signing is not configured; set android/keystore.properties or TYPEBALL_* env vars to produce a signed APK.")
            }
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    if (file("src/main/cpp/CMakeLists.txt").exists()) {
        externalNativeBuild {
            cmake {
                path = file("src/main/cpp/CMakeLists.txt")
                version = "3.31.5"
            }
        }
    } else {
        logger.warn("Typeball: app/src/main/cpp/CMakeLists.txt is missing, building WITHOUT the librime JNI library (no Chinese input).")
    }
}

dependencies {
    implementation(project(":core"))
    implementation("androidx.core:core-ktx:1.20.0")
    implementation("androidx.customview:customview:1.2.0")
    androidTestImplementation("androidx.test:runner:1.7.0")
    androidTestImplementation("androidx.test.ext:junit:1.3.0")
}

// Shared resources are read from ios/ at build time; nothing is copied into git.
abstract class CopyShared @Inject constructor(private val fs: FileSystemOperations) : DefaultTask() {
    @get:OutputDirectory abstract val output: DirectoryProperty
    @get:Internal lateinit var content: Action<CopySpec>
    @get:Internal var required: Map<File, String> = emptyMap()

    @TaskAction
    fun copy() {
        required.forEach { (file, hint) ->
            if (!file.exists()) throw GradleException("Missing shared resource $file. $hint")
        }
        fs.sync {
            into(output)
            content.execute(this)
        }
    }
}

val ios = rootDir.resolve("../iOS")
val pinyinData = ios.resolve("Vendor/pinyin-data")

val syncSharedAssets = tasks.register<CopyShared>("syncSharedAssets") {
    val folders = mapOf(
        "selectric" to ios.resolve("MechanicalUI/selectric"),
        "Samples" to ios.resolve("KeyboardAudio/Samples"),
        "pinyin-data" to pinyinData,
        "NOTICES" to ios.resolve("Vendor/NOTICES"),
    )
    val files = listOf(
        "Shared/Resources/english.sqlite",
        "Shared/Resources/wordlist.txt",
        "Shared/Resources/mixed-words.txt",
    ).map(ios::resolve)
    inputs.files(files, folders.values.map { fileTree(it) }).withPathSensitivity(PathSensitivity.RELATIVE)
    required = (files + (folders.values - pinyinData)).associateWith { "It is part of the iOS tree." } +
        (pinyinData.resolve("build") to "Generate it first: iOS/Scripts/build-pinyin-data.sh")
    content = Action {
        from(files)
        folders.forEach { (name, dir) ->
            from(dir) {
                into(name)
                exclude("**/.DS_Store")
                // Generated assets take precedence over src/main. Keep Android's
                // metal probes and optics even when the shared set has namesakes.
                if (name == "selectric") exclude(
                    "typeball-nickel.png", "typeball-frost.png", "typeball-bevel.png",
                    "typeball-satin.png", "typeball-face.png", "typeball-edge.png",
                    "typeball-optic.png", "typeball-loupe.png",
                )
            }
        }
    }
    doLast {
        // Password and no-learning fields rely on these.
        val private = output.dir("pinyin-data/build").get().asFile.listFiles().orEmpty()
            .filter { it.name.endsWith("_private.schema.yaml") }
        check(private.size == 8 && private.all { "enable_user_dict: false" in it.readText() }) {
            "The pinyin data lacks its schemas without a user dictionary: run iOS/Scripts/build-pinyin-data.sh"
        }
    }
}

androidComponents {
    onVariants { variant ->
        variant.sources.assets!!.addGeneratedSourceDirectory(syncSharedAssets, CopyShared::output)
    }
}
