# Paquetes del mundo de Cantabria · diseño de distribución

## Meta de contenido
- Mínimo **7 GiB reales de mapa instalado**.
- Versión ampliada de hasta **30 GiB de contenido total** si se añaden recursos de alta resolución, interiores, audio, tráfico, variantes de coches y entornos.
- No se crearán archivos vacíos ni duplicados para alcanzar el peso. Cada gigabyte debe corresponder a datos que se vean o se oigan en el juego.

## Distribución propuesta
El APK no debe llevar dentro 7–30 GB. El diseño se divide en:
- **APK base**: motor, menú, controles, garaje, vehículo inicial y cargador de contenido.
- **Paquetes del mapa**: ortofotos PNOA, relieve, carreteras, huellas de edificios, zonas naturales y props, divididos en partes regionales.
- **Paquetes de ampliación**: vehículos, interiores, sonidos de motor, tráfico, clima, vegetación de alta densidad y detalles urbanos.

Las partes de mapa se publicarán como assets de una Release de GitHub, no como un único APK ni como artefactos efímeros de Actions. GitHub admite hasta 2 GiB por asset de Release y no limita el tamaño total de los assets, por lo que las partes deben mantenerse por debajo de ese máximo y dividirse en varios archivos. Cada parte tendrá checksum y versión en un manifiesto.

## Streaming
El juego guardará los paquetes descargados en el almacenamiento privado de la aplicación y cargará solo las teselas cercanas al coche. La instalación completa puede ocupar muchos GB, pero la RAM y VRAM usadas durante la conducción deben permanecer controladas. El jugador podrá elegir qué regiones descargar y conservarlas sin conexión.

## Estado real
La rama actual ya prepara un catálogo de vehículos gratuito y la descarga de modelos CC0. El mapa todavía usa el área central de la versión anterior; el límite administrativo completo, los paquetes regionales, el manifiesto, el descargador reanudable y la publicación de los assets de mapa siguen pendientes. El objetivo de 7 GiB no se debe considerar completado hasta generar los paquetes y medir su tamaño real.
