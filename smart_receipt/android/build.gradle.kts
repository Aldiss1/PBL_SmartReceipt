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
        afterEvaluate {
            val javaTarget = tasks
                .withType<JavaCompile>()
                .firstOrNull()
                ?.targetCompatibility
                ?: return@afterEvaluate
            val normalizedTarget = if (javaTarget == "8") "1.8" else javaTarget
            val jvmTarget = JvmTarget.fromTarget(normalizedTarget)
            tasks.withType<KotlinCompile>().configureEach {
                compilerOptions.jvmTarget.set(jvmTarget)
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
