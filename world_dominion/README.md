# WORLD DOMINION — Android

Primera versión jugable offline de estrategia global. Está aislada en esta carpeta y no cambia la aplicación MIA ni el resto del repositorio.

## Contenido de esta versión
- Mapa estratégico mundial estilizado y jugable.
- Control territorial híbrido por provincias y gobiernos nacionales.
- España como campaña inicial.
- Economía local: dinero, petróleo, acero, alimentos y población reclutable.
- Reclutamiento y edificios instantáneos sujetos a recursos.
- Combate automático y turnos rápidos contra IA.
- Fortificaciones, fábricas, tecnología y guardado local.
- Interfaz en español y orientación horizontal.

## Compilar
Desde la raíz del repositorio:

`gradle -p world_dominion assembleDebug`

La APK de depuración se genera en:

`world_dominion/app/build/outputs/apk/debug/app-debug.apk`

GitHub Actions compila el proyecto y publica la APK en una Release cuando se actualiza esta rama.
