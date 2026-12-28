# Diseño sonoro

Todas las señales de síntesis se generan localmente. Las referencias de frecuencia sirven para explorar timbres. La etiqueta Earth Year / OM corresponde a 136.10 Hz. La opción de 444 Hz sustituye la fundamental. La modulación de 7.83 Hz comienza desactivada. El catálogo creativo de la Octava Cósmica está separado en `Atmosphere.cosmic`. La función `transpose(seconds:into:)` calcula n como el techo de log₂(T) + log₂(límite inferior) y devuelve 2ⁿ/T si cabe en el intervalo solicitado.

## Seis capas

1. **Foundation** mantiene fases en doble precisión. Una tabla circular de 8192 puntos con interpolación lineal produce la fundamental y subarmónicos atenuados a 1/2 y 1/4. El nivel de los graves depende de depth y subbass. Cambiar la afinación modifica el incremento de fase.
2. **Harmonic Field** escoge entre 1.5, 2, 2.5, 3, 4, 6 y 8 veces la base. Se pueden restringir las relaciones desde JSON. A 136.10 Hz, las diez referencias completas son 34.025, 68.05, 136.10, 204.15, 272.20, 340.25, 408.30, 544.40, 816.60 y 1088.80 Hz. La selección ponderada favorece relaciones próximas y graves, excluye duplicados y acota las frecuencias. La complejidad determina entre dos y seis voces, limitadas por las relaciones disponibles. Las ganancias se dividen por la raíz del número de voces. Cada envolvente usa curvas cúbicas de Bézier de pendiente nula en los extremos. El desvío relativo está limitado a unas diezmilésimas.
3. **Breath** interpola la velocidad de un oscilador lento. Una caminata acotada y ruido de gradiente varían el período de 8 a 16 s. Afecta nivel y filtros. La opción experimental añade una modulación de amplitud inferior al 1 %.
4. **Air** colorea ruido independiente por canal. Tres polos aproximan ruido rosa y un integrador con pérdidas aporta marrón. Un paso bajo y una sustracción parcial de graves modulan la banda. El componente lateral regula la decorrelación.
5. **Particles** genera granos aislados de 3 a 8 s con una sinusoide, ruido filtrado y una tabla sintetizada de tres parciales. El intervalo entre comienzos varía de 20 a 90 s. Se reduce por octavas la frecuencia de lectura para mantener el tercer parcial por debajo de Nyquist. No hay reloj de percusión.
6. **Space** mezcla reflexiones a 23.7 y 37.1 ms con retardos a 113.7 y 149.3 ms. Una matriz ortogonal de suma y diferencia proporciona realimentación cruzada amortiguada. Se conserva un centro común al plegar a mono. El motor implementa filtros y reverberación en C para compartir el mismo procesamiento entre salida y exportación.

## Tiempo, cambios y salida

El generador con semilla usa SplitMix64 y ruido de Perlin unidimensional. La caminata cambia cada 1–5 s, las voces duran 30–120 s, el espacio evoluciona en 45–180 s, el aire en 2–5 min y el carácter global en 10–30 min. La repetición requiere la misma versión, frecuencia de muestreo, semilla, parámetros iniciales y secuencia temporal de eventos. Una escena guardada recupera el inicio de la composición, sin guardar el contenido de los retardos.

El control se calcula cada 64 muestras. La mayoría de parámetros continuos siguen un filtro de primer orden. La ganancia usa rampas por muestra. Dos bancos preasignados permiten fundidos de cuatro segundos al cambiar elemento, semilla o relaciones. Los retardos comparten la cola. La salida usa bloqueo de continua a 18 Hz, atenuación global, limitador estéreo enlazado con techo de 0.82 y liberación de 220 ms, comprobaciones de finitud y un tope de emergencia de 0.96. El formato de salida interno es Float32 estéreo. Se acepta una tasa del dispositivo de 16 a 192 kHz, con referencia de 48 kHz para WAV.

El prototipo de escucha de Python comparte presets, relaciones, escalas de tiempo y objetivos de timbre. Tiene otro generador aleatorio, otra coloración del ruido y otra implementación espacial. Sus archivos permiten comparar la dirección artística antes de disponer de la salida nativa.

## Ensamble y avisos

El ensamble comparte la fundamental con las capas originales. Cuatro voces de síntesis aditiva evocan familias instrumentales. Los perfiles espectrales de seis parciales cambian con el timbre y el brillo. El motor interpola registros de octava sincronizados en fase. Los parciales próximos al límite de Nyquist se atenúan según el registro más alto.

Las frases eligen por ponderación entre 1, 9/8, 5/4, 3/2, 5/3 y 2. Un arco compartido de ruido de gradiente alterna extensiones posibles. Cada instrumento privilegia intervalos próximos y modifica su siguiente frase según los eventos. El control de crecimiento modela duración y envolvente. Las texturas naturales usan ruido filtrado en estéreo. Lluvia añade gotas cortas amortiguadas, las olas combinan oleaje y brillo y el viento deriva por ráfagas. El nivel de cada canal sigue la máxima presencia solicitada por las sesiones activas.

Los avisos se generan una vez después de mezclar los bancos de escena y antes de las reflexiones y del limitador. Cada uno despliega dos o tres osciladores con entradas escalonadas y una cola de hasta tres segundos. Bloom usa 1, 3/2 y 2. Chime usa 2, 3 y 4. Harp usa 3/2, 5/2 y 3. Halo usa 1, 2 y 3. El número de evento evita reiniciar la envolvente con cada actualización de controles.


## Avisos afinados 0.5

Las secuencias nuevas conservan la frecuencia al dispararse y ajustan el registro por octavas. Las campanas descienden en proporciones 4, 3 y 2. Las gotas ascienden de 2 a 3. El bronce usa 1.5, 2 y 1.5. Las láminas recorren 2, 2.5 y 3. Los ataques duran entre 22 y 45 ms y los parciales se suman antes del limitador. Los avisos tienen una rampa de entrada independiente para poder oír la primera nota durante un fundido lento.

El mezclador reserva los bits 11 y 12 para la categoría y los 16 superiores para el disparo. Agrupa repeticiones del mismo tipo durante tres segundos. Separa categorías distintas al menos 950 ms y descarta disparos que llegan 350 ms tarde respecto a su instante programado. Los niveles se capturan al comenzar el aviso para que un nuevo evento no modifique la cola anterior.
