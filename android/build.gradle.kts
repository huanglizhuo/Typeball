// AGP 9 compiles Android Kotlin itself; declaring the Kotlin plugin here picks the compiler for both modules.
plugins {
    id("com.android.application") version "9.5.3" apply false
    id("org.jetbrains.kotlin.jvm") version "2.4.21" apply false
}
