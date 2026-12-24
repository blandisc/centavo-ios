# Vueltas de mejora

Cada vuelta recorre la app con un lente. Los lentes y cómo se hace: skill `vueltas-de-mejora` de la casa.

## 2026-12-24 · Datos a salvo (en curso, sobre 42d4159)
**Corregido**
- Al restaurar en un iPhone nuevo, un cobro que se anota solo perdía su ícono y su color. Prueba: `SubscriptionMergeTests`.
- Las copias que se sacan del iPhone antes de instalar no traían «Mi dinero». Prueba: `Tools/test-dia-de-instalar.py`.
- Dos iPhone anotaban el mismo cobro fijo y se borraba el corregido: ahora la corrección se queda. Prueba: `RecurringExpensesTests`.
- Dos iPhone pasaban el mismo cobro a «Solo» y se borraba uno de los dos pagos de Wallet: ahora quedan los dos. Misma prueba.
- Importar un CSV con iCloud a medio bajar duplicaba el historial: ahora se pregunta antes, como al restaurar. Sin prueba automática: el estado de iCloud no se puede fingir en el simulador.

**Descartado**
- Conservar la copia corregida en vez de pasar la corrección: con el cambio todavía en camino, cada iPhone podía borrar la del otro.
- Los pagos sin anotar no viajan en el respaldo: es una decisión escrita (2026-11-11), se quedan en su iPhone.
- Respaldo del día con menos gastos, sin espacio en iCloud o con «Mi dinero» dañado: ya se guarda aparte y se avisa.

**Falta**
- Con dos iPhone: borrar o cambiarle el día a un cobro anotado solo, y que el otro, sin sincronizar, lo reponga.
- Con dos iPhone: categorías, tarjetas y reglas se reemplazan enteras; si cada uno cambió algo sin internet, queda lo de uno.
- Un cobro de fin de mes anotado de noche puede saltarse un mes al viajar a otro huso.
- Recorrido con la app: 363 → «Cobros» → 363, y respaldar y restaurar, en un simulador.
