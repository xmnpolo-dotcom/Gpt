# VitaVehicle – Cantabria (reconstrucción en curso)

Proyecto Godot 4.3 para Android ARM64, separado de MIA.

## Territorio y detalle visual
- El rectángulo cartográfico central actual se cubre con una cuadrícula de aproximadamente 192 ortofotos PNOA de 4096 × 4096.
- Las imágenes se descargan a 0,88 m/píxel, con solape entre teselas; el proyecto las carga/libera alrededor del coche.
- El fondo PNOA general conserva la fotografía real y rellena únicamente huecos blancos/no-data con relieve SRTM y usos de suelo OSM.
- Carreteras y huellas de edificios de OpenStreetMap; relieve SRTM.
- Recorrido desde Santander por Solares, Peña Cabarga, Cabárceno, Torrelavega, Polanco y Los Corrales.

## Objetivo de tamaño
La cuadrícula de imágenes de 4K se empaqueta como recursos importados de Godot (ETC2/ASTC), evitando arrastrar duplicados y archivos de desarrollo al APK. map_data.json se incluye expresamente porque el juego lo lee como archivo de datos. El tamaño final se medirá en el APK exportado; no se considera logrado hasta comprobar el archivo generado.

## Correcciones técnicas incluidas
- Mallado de terreno alineado con el paso de muestreo.
- Todas las carreteras y edificios del conjunto descargado, sin topes artificiales de 12.000/1.200 elementos.
- Inicio en Santander.
- Pantalla de carga con porcentaje, tiempo transcurrido y estimación restante.
- Streaming por proximidad de teselas PNOA 4K para no cargar todo el mapa en memoria.

## Límites
La cobertura aún se limita al rectángulo central definido en generate_cantabria_map.py; no representa toda Cantabria. El coche principal importado es un recurso CC0 provisional; faltan más vehículos, tráfico, interiores, físicas avanzadas, sonido, clima, ciclo día/noche y expansión al conjunto de la comunidad. El antiguo APK no incluía la fuente editable original, por lo que esta rama es una reconstrucción sobre el proyecto Godot disponible, no una fusión directa del binario antiguo.

## Compilación
El workflow Build VitaVehicle Cantabria APK genera un APK Android ARM64 de depuración y lo publica como artefacto de GitHub Actions.
