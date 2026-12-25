package dev.sadhana.sadhana

import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.sqrt
import org.junit.Assert.*
import org.junit.Test

class SoundSettingsTest {
    @Test fun defaults() {
        assertEquals(200, SoundLevel.ALARM.defaultPercent)
        assertEquals(67, SoundLevel.TICK.defaultPercent)
        assertEquals(100, SoundLevel.FINISH.defaultPercent)
        assertEquals(100, SoundLevel.VOICE.defaultPercent)
    }

    @Test fun maleVoiceHints() {
        assertTrue(isMaleVoice("ru-ru-x-rud-local", emptySet()))
        assertTrue(isMaleVoice("en-us-x-iol-local", emptySet()))
        assertTrue(isMaleVoice("other", setOf("gender=male")))
        assertFalse(isMaleVoice("en-US-female", setOf("female")))
        assertFalse(isMaleVoice("ru-ru-x-ruc-local", emptySet()))
    }

    @Test fun amplifiedAlarmsKeepHeadersAndPolarityWithoutClipping() {
        val sounds = File("src/main/res/raw").listFiles()!!.filter { it.name.startsWith("finish_") }
        assertTrue(sounds.isNotEmpty())
        for (sound in sounds) {
            val original = sound.readBytes()
            val louder = original.copyOf()
            amplifyWave(louder, 2f)
            assertArrayEquals(original.copyOf(44), louder.copyOf(44))
            val before = ByteBuffer.wrap(original).order(ByteOrder.LITTLE_ENDIAN)
            val after = ByteBuffer.wrap(louder).order(ByteOrder.LITTLE_ENDIAN)
            var energy = 0.0
            var boosted = 0.0
            for (offset in 44 until original.size step 2) {
                val x = before.getShort(offset).toInt()
                val y = after.getShort(offset).toInt()
                assertTrue(x * y >= 0)
                assertTrue(y in -32766..32766)
                energy += x * x
                boosted += y * y
            }
            val ratio = sqrt(boosted / energy)
            assertTrue("${sound.name}: $ratio", ratio in 1.8..2.0)
        }
    }
}
