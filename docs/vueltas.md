# Vueltas de mejora

Cada vuelta recorre la app con un lente. Los lentes y cómo se hace: skill `vueltas-de-mejora` de la casa.

## 2026-12-24 · Datos a salvo (en curso, sobre 42d4159)
**Corregido**
- Al restaurar en un iPhone nuevo, un cobro que se anota solo perdía su ícono y su color. Prueba: `SubscriptionMergeTests`.
- Las copias que se sacan del iPhone antes de instalar no traían «Mi dinero». Prueba: `Tools/test-dia-de-instalar.py`.

**Descartado**
- Los pagos sin anotar no viajan en el respaldo: es una decisión escrita (2026-11-11), se quedan en su iPhone.
- Respaldo del día con menos gastos, sin espacio en iCloud o con «Mi dinero» dañado: ya se guarda aparte y se avisa.

**Falta**
- Captura, sincronización y actualización: segunda lectura en curso.
- Recorrido con la app: 363 → «Cobros» → 363, y respaldar y restaurar, en un simulador.
