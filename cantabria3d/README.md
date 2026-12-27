# VitaVehicle – Cantabria

Proyecto Godot 4.3 para Android ARM64. La rama `vitavehicle-7gb-world` separa el objetivo de contenido grande de la versión principal y de MIA.

# VitaVehicle · Objetivo de mundo abierto 7–30 GB

## Objetivo de contenido
- **Mapa de Cantabria: mínimo 7 GB instalados**, con ortofotografía PNOA real, teselas de detalle, relieve, carreteras, edificios, vegetación, señalización y audio ambiental.
- **Edición completa: objetivo de hasta 30 GB**, añadiendo paquetes de vehículos, interiores, sonidos, variantes de tráfico, materiales y recursos de entorno.
- Estos son objetivos de tamaño, no cifras ya alcanzadas. No se crean archivos de relleno para inflar el peso.

## Instalación Android
No se meterá todo dentro de un APK monolítico. El diseño previsto separa:
1. APK base: motor, interfaz, controles, carga y un vehículo inicial.
2. Paquete de mundo: datos y recursos de Cantabria, descargables por regiones.
3. Paquetes adicionales: catálogo de coches, interiores, sonido, tráfico y recursos de alta calidad.

Los paquetes regionales permitirán reanudar descargas y conservar el mapa sin tener que reinstalar la aplicación. La carga del mundo se hará por proximidad para limitar RAM y memoria gráfica.

## Catálogo de vehículos
Todos los vehículos que aparezcan en el catálogo inicial son gratuitos y están disponibles desde el principio. No hay dinero, requisitos, nivel, anuncios ni desbloqueos.

Cada coche tiene sus propios valores de potencia, par, peso, velocidad máxima, aceleración 0–100, tracción, batalla, neumáticos, frenos, aerodinámica y relaciones de cambio. El modelo visual se carga desde su GLB correspondiente y la simulación utiliza esas diferencias.

Los primeros ocho son modelos genéricos de biblioteca CC0; sus nombres describen la clase y no afirman que sean modelos oficiales de SEAT, Ferrari u otras marcas. La comparación «tipo Ibiza frente a clase Ferrari» sirve para explicar el salto de prestaciones, no una licencia de marca.

## Estado actual de mapa
La generación de mapa existente todavía cubre el rectángulo central de Cantabria configurado en `generate_cantabria_map.py`. Falta sustituirlo por la cobertura administrativa completa, dividir los datos en paquetes regionales y ejecutar la descarga de ortofotos de todo el territorio. El objetivo de 7 GB no está completado aún.

## Próximas fases técnicas
- Obtener el límite administrativo completo de Cantabria y usarlo para cortar datos y teselas.
- Dividir carreteras, edificios, relieve y ortofotos por celdas espaciales para streaming.
- Crear manifiesto de paquetes con tamaño, checksum y estado de descarga.
- Llevar el catálogo de vehículos a un sistema de selección del garaje y ajustar la física con pruebas de aceleración, frenada y curva.
- Medir el tamaño real de cada paquete y el consumo de RAM/VRAM en el Xiaomi antes de declarar una build como final.


## Compilación
El workflow Build VitaVehicle Cantabria APK genera un APK Android ARM64 de depuración y lo publica como artefacto de GitHub Actions. El APK base sigue siendo independiente de los paquetes grandes de contenido.

## Licencias y atribución
- Ortofotografía PNOA: datos del CNIG/IGN; reconocer su origen y propiedad conforme a CC BY 4.0.
- Datos de carreteras y edificios: OpenStreetMap contributors, ODbL 1.0; mostrar atribución legible en el mapa y en los créditos.
- Vehículos iniciales: modelos GLB CC0 1.0 de Mint.

[Plan de paquetes del mundo](MAP_CONTENT_PLAN.md) · [Catálogo de vehículos](vehicles/README.md)
