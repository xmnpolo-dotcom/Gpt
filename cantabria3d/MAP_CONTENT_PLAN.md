# Paquetes del mundo de Cantabria · diseño de distribución

## Meta de contenido
- Mínimo **7 GiB reales de mapa instalado**.
- Versión ampliada de hasta **30 GiB de contenido total** si se añaden ortofotos de mayor resolución, interiores, audio, tráfico, variantes de coches y entornos.
- No se crearán archivos vacíos ni duplicados para alcanzar el peso. Cada gigabyte debe corresponder a datos que se vean o se oigan en el juego.

## Distribución Android
- **APK base**: motor, interfaz, controles, garaje, vehículo inicial y gestor de paquetes.
- **Paquetes del mapa**: ortofotos PNOA, metadatos de teselas, relieve, carreteras, edificios y zonas naturales.
- **Paquetes adicionales**: modelos, interiores, sonidos de motor, tráfico, clima, vegetación de alta densidad y detalles urbanos.

El juego guarda los ZIP regionales en `user://world_packages`. El gestor `WorldPackageManager.gd` lee el manifiesto remoto, descarga cada ZIP a un archivo temporal, verifica SHA-256 y abre el archivo como ZIP sin descomprimir todas sus imágenes. La malla 3D pide solo las teselas cercanas al coche. El menú **MUNDO / DESCARGAS** muestra paquetes disponibles, progreso y ocupación local.

## Distribución de archivos
Los paquetes se publicarán como assets de una Release de GitHub, no como artefactos efímeros de Actions. GitHub permite hasta 1.000 assets por release y cada archivo debe ser inferior a 2 GiB; por eso cada ZIP regional se dividirá en partes de aproximadamente 300–500 MiB. Cada entrada del manifiesto contendrá ID, región, tamaño en bytes, URL y SHA-256. <https://docs.github.com/en/repositories/releasing-projects-on-github/about-releases>

## Regiones y streaming
La cobertura definitiva debe seguir el límite administrativo real de Cantabria (relación OSM `boundary=administrative`, `admin_level=4`, `name=Cantabria`), no un rectángulo que incluya zonas de otras comunidades o del mar. Las teselas se dividirán por sectores, con nombres únicos y un archivo `tiles.json` dentro de cada ZIP que describe nombre, centro local y tamaño de cada foto.

El cargador abre los ZIP instalados y lee JPEG individuales bajo demanda. La RAM y VRAM se limitan a un radio de streaming; el almacenamiento instalado puede crecer a varios GiB sin cargar todas las texturas de golpe.

## Catálogo de vehículos
Los ocho coches iniciales del garaje son gratuitos y no tienen requisitos. Cada uno tiene potencia, par, peso, caja, tracción, agarre, batalla, frenos, aerodinámica y velocidad máxima propios. Consulta `vehicles/README.md`. Los modelos genéricos CC0 no representan reproducciones oficiales de marcas.

## Estado real
El gestor de paquetes y el menú de descargas están incorporados en la rama, pero el manifiesto todavía no contiene regiones publicadas. El generador sigue cubriendo solo el rectángulo central de la beta. Falta obtener el polígono administrativo completo, crear y validar los ZIP por sectores, medir su tamaño real y publicarlos en Releases. **El objetivo de 7 GiB no está completado todavía.**
