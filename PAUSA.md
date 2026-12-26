# Pausa del 26 de diciembre de 2026, 02:46

Todo el trabajo está detenido por orden del dueño. No se retoma nada hasta que lo diga. Nada se instaló ni se subió a TestFlight.

## Punto de retorno
- Rama `dia-en-que-tocaba`. **Código congelado: `93459be`.** Lo que sigue en la rama son solo estas notas y `docs/pausa/`.
- `version-de-cierre` (`4a356cb`), la candidata anterior, sigue intacta y solo en esta Mac.
- En la Mac nueva, `~/trabajo/pausa/` tiene copia del guion, los registros y la prueba.

## Qué pasó
- Con `93459be` pasaron `verify.sh`, 830 pruebas de lógica y 542 de datos.
- El segundo revisor no encontró nada alto: 2 medios y 2 bajos, corregidos.
- El correo definitivo ya está en `Report.swift` y se quitó el freno de `testflight.sh`.
- «Cobros»: el cálculo que reconoce los pagos queda entre 1 % más rápido y 6 % más lento que la 454 (medido en `24d12ae`, sin el último arreglo).

## Examen (`docs/pausa/examen5.sh 1000001`, registro en `docs/pausa/examen5.log`)
| Parte | Semillas desde | Resultado |
| --- | --- | --- |
| Fijas y combinaciones cortas (45,080) | — | 0 fallas |
| Un iPhone, cambia y detiene (8,000) | 1200001 | **1 repetido** (1203501) |
| Un iPhone, dos iguales (8,000) | 1300001 | 0 fallas |
| Dos iPhone, cambia y detiene (16,000) | 1220001 | 54 repetidos, 5 aparte; 0 perdidos |
| Dos iPhone, dos iguales (16,000) | 1320001 | 95 repetidos, 1 aparte, **1 «aparece otro cobro»** (1334238); 0 perdidos |
| Zonas, cambia y detiene (8,000) | 1240001 | **a medias: no cuenta** |
| Zonas, dos iguales (4,000) | 1340001 | falta |
| Un iPhone (8,000) | 1100001 | falta |
| Dos iPhone (16,000) | 1000001 | falta |
| Zonas (16,000) | 1020001 | falta |

**La puerta no se cumple todavía:** con un solo iPhone se pide cero de todo y salió un repetido. Falta ver esa historia y la 1334238.
Si no se cambia el código, el examen sigue desde «Zonas, cambia y detiene». Si se cambia cómo se anota, se junta o se detiene un cobro, se repite entero con semillas nuevas.

## Qué falta, en orden
1. Abrir las historias 1203501 (`--cambia --detiene --uno`) y 1334238 (`--iguales`), y llevar las causas a Torre.
2. Dos cobros iguales contra la versión nueva: `docs/pausa/PruebaDosIguales.swift.txt` (se copia a `CentavoTests/`). Compiló, pero se detuvo sin ningún resultado. En la 454 se pierden gastos al pasar uno de «Solo» a «Cuando llegue mi pago» y de regreso; el otro puede dejar de anotarse.
3. Terminar el examen y contarlo junto con el segundo revisor.
4. Vuelta completa de datos y pantallas (iOS 26 y 27, inglés, letra grande, Duo, actualizar desde la 417 y la 454, reporte en los dos idiomas).
5. Capturas y video para Marketing, `main`, y después instalar o subir solo con la orden del dueño.
6. Si cambia el nombre en inglés: `docs/pausa/nombre-ingles.md`.

Al retomar se borran `PAUSA.md`, `docs/pausa/`, la copia de trabajo `antes` y, en la Mac nueva, `~/trabajo/centavo/iguales`, `~/trabajo/dd-centavo-iguales` y `~/trabajo/tmp-iguales`.
