# Una sola decisión por cobro (S1)

25 dic 2026. Diseño, antes del código. Corrige que un cobro deje de repetirse, o se repita de dos maneras, al ir y venir entre «Solo» y «Cuando llegue mi pago».

## Por qué falla hoy
- «Solo» vive en el gasto (iCloud, campo por campo). «Cuando llegue mi pago» vive en los ajustes (otro camino, y lo borrado gana siempre).
- Cada camino elige a su ganador sin preguntarle al otro. Pueden ganar los dos «no» o los dos «sí».
- Con un solo iPhone: queda un aviso viejo de «se detuvo», y el cobro que vuelve a «Solo» se toma por el de otro iPhone.

## Qué se guarda
Una lista nueva en los ajustes que se sincronizan, `formasDeCobro`. El modelo guardado de los gastos no cambia. Un renglón por serie:

| Dato | Para qué |
|---|---|
| `serie` | El identificador de siempre. No cambia al ir y venir. |
| `forma` | `solo`, `pago` o `ninguna` (la persona la quitó). |
| `cuando` | Fecha de la elección: la hora del iPhone, o un segundo después de la última que ya conocía, la que sea mayor. |
| `ficha` | Lo necesario para armar cualquiera de las dos: nombre, comercios, monto, moneda, regla, primer día, día del mes, si cuenta, categoría, ícono y color. |

Tamaño: iCloud da 1 MB para todos los ajustes. Un renglón mide menos de 1 KB y hay uno por serie, no por cambio. Los `ninguna` guardan solo `serie`, `forma` y `cuando`.

## Quién decide
1. Solo la persona escribe una decisión: al crear, cambiar de forma, dejar de repetir, borrar la serie o deshacer. La app nunca, salvo los dos casos de abajo (454 y respaldo).
2. Entre dos decisiones gana la de `cuando` mayor. Si empatan, gana `pago`, luego `solo`, luego `ninguna`; si aún empatan, la ficha mayor en orden de texto. Es la misma en los dos iPhone.
3. Se guarda junto con el gasto: las dos cosas o ninguna (`PairedSave`).

## Quién obedece
Un solo paso, al abrir y al llegar algo de iCloud, antes de anotar lo que ya toca. Lee la decisión y deja lo demás igual a ella:
- **`pago`:** queda una espera viva, con un identificador calculado de `serie` y `cuando`, igual en los dos. Las otras esperas de la serie se quitan. Los gastos de la serie dejan de repetirse y se quedan como historial. Se quita el plan.
- **`solo`:** se quitan todas las esperas. Repite un solo gasto: el que ya repite; si hay varios, el que escoge la regla de hoy; si no hay ninguno, el último de la serie.
- **`ninguna`:** no queda espera, plan ni gasto que repita. El historial se queda.
- Con decisión, los avisos de «se detuvo» no cuentan. Se siguen escribiendo para un iPhone con la 454.
- Este paso nunca borra un gasto. Solo cambia si repite.
- Hacerlo dos veces da lo mismo que una.

**Si falta algo.** La decisión puede llegar antes que sus gastos. Con `solo` y ningún gasto de la serie, Cobros muestra la serie con su ficha. Si pasado un día completo sigue sin llegar, se arma el plan desde la ficha, empezando en el primer día todavía sin anotar. Si el gasto llega después, el plan se quita.

El plan que arma la app lleva un identificador nuevo, calculado de `serie` y `cuando`: lo que una vez se quitó de los planes no vuelve con el mismo.

**Nunca en silencio.** Una serie con decisión `solo` o `pago` siempre aparece en Cobros, aunque lo demás falle.

## Los cobros que ya existen
- Sin decisión, siguen con las reglas de hoy. No se escribe nada al actualizar.
- La primera vez que la persona los cambia, nace su decisión.
- La 417 y la 454 ya traen el cambio de forma y no guardan la decisión. Al actualizar no se convierte nada: lo que haya sigue igual hasta el siguiente cambio.
- Un cobro que ya dejó de repetirse por esta falla no se revive: no se distingue de uno que la persona detuvo.

## Con un iPhone que sigue en la 454
Ese iPhone no lee ni borra la decisión.
- Si en él se cambia una serie con decisión, el actualizado lo acepta como elección nueva solo cuando hay prueba completa y con fecha posterior: una espera viva nueva, o la espera quitada y un gasto que repite. Escribe entonces la decisión con esa fecha.
- Si la prueba no es completa, manda la decisión que ya había y el cambio de la 454 se regresa. Es un riesgo que se acepta por escrito: hay que actualizar los dos.

## Con el reloj mal puesto
- Si un iPhone ya conocía la otra decisión, la suya queda después, aunque su reloj vaya atrasado.
- Si ninguno conocía la del otro, gana el reloj más adelantado. Puede ganar la elección equivocada, pero siempre queda una, y la persona la corrige con un toque.
- Un reloj muy adelantado no bloquea nada: el siguiente cambio queda un segundo después.

## Al restaurar un respaldo
- Lo que trae el respaldo manda: cada decisión suya se escribe otra vez con la fecha de la restauración.
- Una serie del respaldo sin decisión, que aquí sí la tenía, recibe una nueva según como viene en el respaldo.
- Una serie que no está en el respaldo queda en `ninguna`.
- Las esperas restauradas cambian de identificador; la decisión apunta al nuevo.

## Lo que siempre debe cumplirse
1. Cada serie con decisión `solo` o `pago` tiene exactamente una forma. Con `ninguna`, cero.
2. Los dos iPhone terminan iguales.
3. Ningún gasto ya anotado se pierde ni se repite por cambiar de forma.
4. La forma final es la de la decisión que gana.

## Cómo se prueba
- Todas las combinaciones de hasta cinco pasos (crear, a «Solo», a «Cuando llegue mi pago», llega un pago, borrar, sincronizar), con uno y dos iPhone.
- Las semillas 45 y 1436 quedan como pruebas fijas.
- Examen grande con semillas nuevas. Puerta: un iPhone, cero de todo; dos iPhone, cero perdidos, cero series muertas y cero con dos formas.
