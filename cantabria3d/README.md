# VitaVehicle – Cantabria (fase de reconstrucción)

Proyecto Godot 4.3 para Android ARM64, separado de MIA.

## Qué contiene esta rama
- Ortofotografía PNOA general y parches de detalle alrededor de las localidades del recorrido.
- Datos OSM para carreteras, edificios y usos del suelo.
- Relieve SRTM y ruta entre Santander, Solares, Peña Cabarga, Cabárceno, Torrelavega, Polanco y Los Corrales de Buelna.
- Vehículo procedural provisional, controles táctiles, acelerómetro y minimapa.
- Primera pantalla de carga con porcentaje, tiempo transcurrido y estimación de tiempo restante.

## Correcciones de esta fase
- Se corrige el mallado del terreno: antes se muestreaba cada dos celdas pero se dibujaba solo una, dejando huecos.
- Se usan todas las carreteras y huellas de edificio entregadas por el generador, en vez de limitar el juego a 12.000 carreteras y 1.200 edificios.
- La ruta generada empieza en Santander.
- Se amplía la distribución de vegetación a lo largo de la ruta.

## Límites que todavía quedan
Esta rama sigue siendo una reconstrucción/prototipo, no el juego final de 2 GB. La cobertura cartográfica actual se limita al rectángulo central definido en generate_cantabria_map.py; no equivale a toda Cantabria. El coche y varios elementos urbanos siguen siendo provisionales y falta integrar modelos 3D de calidad, tráfico, interiores, físicas avanzadas, audio y streaming por sectores. El APK anterior no incorporaba el proyecto original editable del juego, así que esta fase corrige el proyecto Godot disponible sin fingir que ya se ha fusionado el binario antiguo.

## Compilación
El workflow Build VitaVehicle Cantabria APK genera un APK Android ARM64 de depuración y lo publica como artefacto de GitHub Actions.
