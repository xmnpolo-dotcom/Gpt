# VitaVehicle – Cantabria (prototipo inicial)

Proyecto Godot 4 para Android, independiente de la aplicación MIA que ya existe en este repositorio.

## Controles
- Inclina el teléfono lateralmente para girar (sensor acelerómetro).
- Botón Calibrar para fijar la posición neutra del móvil.
- Botón Giro ON/OFF para activar o desactivar la inclinación.
- GAS y FRENO táctiles.
- En PC: W/A/S/D o flechas y controles en pantalla.

## Alcance de esta primera compilación
Incluye una escena 3D procedural con terreno ondulado, carretera de prueba, vegetación, casas, señales con los nombres de Los Corrales de Buelna, Torrelavega, Polanco, Santander, Solares, Peña Cabarga y Cabárceno, coche básico y cámara de seguimiento.

**Aviso:** este primer prototipo todavía no contiene un mapa cartográfico real de Cantabria ni las carreteras exactas, edificios reales, tráfico, colisiones físicas completas o navegación por municipios. El paisaje y el trazado son aproximados y se generan dentro del juego. No debe confundirse con la versión final que persigue el proyecto.

## Compilación
El workflow Build VitaVehicle Cantabria APK compila el APK Android de 64 bits (ARM64) y lo publica como artefacto de GitHub Actions. Se puede iniciar manualmente desde la pestaña Actions del repositorio.

El APK de depuración se llama VitaVehicle-Cantabria.apk.
