package com.rmidali.cie_reader

import android.graphics.Bitmap
import com.gemalto.jp2.JP2Decoder
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream

object Jpeg2000Decoder {
    fun decodeToPng(jpeg2000Bytes: ByteArray): ByteArray {
        val bitmap: Bitmap = ByteArrayInputStream(jpeg2000Bytes).use { input ->
            JP2Decoder(input).decode()
                ?: throw IllegalStateException("JP2Decoder ha restituito un bitmap nullo")
        }

        return ByteArrayOutputStream().use { output ->
            val encoded = bitmap.compress(Bitmap.CompressFormat.PNG, 100, output)
            if (!encoded) {
                throw IllegalStateException("Compressione PNG fallita")
            }
            output.toByteArray()
        }
    }
}
