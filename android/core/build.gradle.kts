import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("org.jetbrains.kotlin.jvm")
}

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

kotlin {
    compilerOptions.jvmTarget.set(JvmTarget.JVM_17)
}

dependencies {
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.xerial:sqlite-jdbc:3.50.3.0")
    testImplementation("org.json:json:20250517")
}

// Shared vectors and the real iOS resources are read in place from the repository.
tasks.test {
    val repo = rootDir.parentFile
    systemProperty("repo", repo.path)
    inputs.dir(repo.resolve("testdata"))
    inputs.dir(repo.resolve("iOS/Shared/Resources"))
}
