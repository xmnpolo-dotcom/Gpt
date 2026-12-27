# VitaVehicle – Cantabria (reconstrucción en curso)

Proyecto Godot 4.3 para Android ARM64, separado de MIA.

## Contenido cartográfico
- Corredor de conducción por Santander, Solares, Peña Cabarga, Cabárceno, Torrelavega, Polanco y Los Corrales.
- Ortofotografía PNOA general.
- Parches PNOA 4K a lo largo de la ruta para acercamientos; los parches se cargan y liberan alrededor del coche.
- Carreteras, edificios y zonas naturales de OpenStreetMap.
- Relieve SRTM.

## Correcciones técnicas incluidas
- Malla de terreno con muestreo de dos celdas y geometría alineada, sin dejar huecos entre triángulos.
- Render de todas las carreteras y edificios del conjunto descargado, sin topes artificiales de 12.000/1.200 elementos.
- Ruta y punto inicial en Santander.
- Pantalla de carga con porcentaje, tiempo transcurrido y estimación restante.
- Ortofotos de detalle en alta resolución distribuidas a lo largo de la ruta y streaming por proximidad para limitar la memoria usada.

## Estado real
Este proyecto sigue en reconstrucción y aún no es la versión final de 2 GB. La zona cartográfica actual es el rectángulo central definido en el generador, no toda Cantabria. El coche principal sigue siendo provisional y faltan modelos de vehículos de calidad, tráfico, interiores, físicas avanzadas, sonido, clima, ciclo día/noche y una ampliación cartográfica de toda la comunidad. El antiguo paquete Android no incluía la fuente editable del juego, por lo que no se puede fingir una fusión directa desde ese APK.

El objetivo de tamaño se alcanzará añadiendo datos cartográficos y recursos gráficos de alta resolución que mejoren el mundo, no archivos de relleno.

## Compilación
El workflow Build VitaVehicle Cantabria APK genera un APK Android ARM64 de depuración y lo publica como artefacto de GitHub Actions.
