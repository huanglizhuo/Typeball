plugins {
    id("com.android.application")
}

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
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        ndk { abiFilters += "arm64-v8a" }
        externalNativeBuild { cmake { arguments += "-DANDROID_STL=c++_static" } }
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
        logger.warn("ClothType: app/src/main/cpp/CMakeLists.txt is missing, building WITHOUT the librime JNI library (no Chinese input).")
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
        "Shared/Resources/skins.json",
        "ClothType/LaunchAnimation.mp4",
        "ClothType/Assets.xcassets/LaunchPoster.imageset/LaunchPoster.jpg",
        "ClothType/Assets.xcassets/WorkbenchBrand.imageset/WorkbenchBrand.png",
    ).map(ios::resolve)
    inputs.files(files, folders.values.map { fileTree(it) }).withPathSensitivity(PathSensitivity.RELATIVE)
    required = (files + (folders.values - pinyinData)).associateWith { "It is part of the iOS tree." } +
        (pinyinData.resolve("build") to "Generate it first: iOS/Scripts/build-pinyin-data.sh")
    content = Action {
        from(files)
        folders.forEach { (name, dir) -> from(dir) { into(name); exclude("**/.DS_Store") } }
        // The schema for fields that must not be remembered: same dictionary and prism, no user dictionary.
        from(pinyinData.resolve("build/clothtype_pinyin.schema.yaml")) {
            into("pinyin-data/build")
            rename { "clothtype_pinyin_private.schema.yaml" }
            filter { line: String ->
                line.replace("schema_id: clothtype_pinyin", "schema_id: clothtype_pinyin_private")
                    .replace("enable_user_dict: true", "enable_user_dict: false")
            }
        }
    }
    doLast {
        val schema = output.file("pinyin-data/build/clothtype_pinyin_private.schema.yaml").get().asFile.readText()
        check("schema_id: clothtype_pinyin_private" in schema && "enable_user_dict: false" in schema) {
            "The built pinyin schema changed: cannot derive the schema without a user dictionary."
        }
    }
}

// The launcher icon art is the iOS app icon itself.
val syncSharedRes = tasks.register<CopyShared>("syncSharedRes") {
    val icon = ios.resolve("ClothType/Assets.xcassets/AppIcon.appiconset/ClothType-Lavender.png")
    inputs.files(icon)
    required = mapOf(icon to "It is part of the iOS tree.")
    content = Action {
        from(icon) { into("drawable-nodpi"); rename { "ic_launcher_art.png" } }
    }
}

androidComponents {
    onVariants { variant ->
        variant.sources.assets!!.addGeneratedSourceDirectory(syncSharedAssets, CopyShared::output)
        variant.sources.res!!.addGeneratedSourceDirectory(syncSharedRes, CopyShared::output)
    }
}
