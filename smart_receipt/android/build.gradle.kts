import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import org.jetbrains.kotlin.gradle.tasks.KotlinCompile

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

// Align Kotlin JVM target with Java targetCompatibility for Android library
// plugins (e.g. tflite_flutter sets Java 11 while AGP 9.1 built-in Kotlin
// defaults to the host JDK 21).
subprojects {
    if (name != "app") {
        plugins.withId("com.android.library") {
            tasks.withType<KotlinCompile>().configureEach {
                val javaTaskName = name.replace("Kotlin", "JavaWithJavac")
                val javaTarget = (tasks.findByName(javaTaskName) as? JavaCompile)
                    ?.targetCompatibility
                    ?: run {
                        val androidExt = extensions.findByName("android")
                        val compileOptions = androidExt
                            ?.javaClass
                            ?.methods
                            ?.firstOrNull { it.name == "getCompileOptions" }
                            ?.invoke(androidExt)
                        compileOptions
                            ?.javaClass
                            ?.methods
                            ?.firstOrNull { it.name == "getTargetCompatibility" }
                            ?.invoke(compileOptions)
                            ?.toString()
                    }
                    ?: "11"
                val normalized = if (javaTarget == "8") "1.8" else javaTarget
                compilerOptions.jvmTarget.set(JvmTarget.fromTarget(normalized))
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
