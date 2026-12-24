<p align="center"><a href="README.md">English</a> · Español</p>

<p align="center">
  <img src="Centavo/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="112" alt="Ícono de Al día">
</p>

<h1 align="center">Al día.</h1>
<p align="center"><strong>Sabe en qué se va tu dinero.</strong></p>
<p align="center">Un diario de gastos para iPhone. Sin hojas de cálculo y sin la clave de tu banco.</p>
<p align="center"><a href="https://github.com/blandisc/centavo-ios/actions/workflows/ci.yml"><img alt="Estado de la compilación" src="https://github.com/blandisc/centavo-ios/actions/workflows/ci.yml/badge.svg"></a></p>
<p align="center">iOS 26 o posterior · SwiftUI · Español e inglés</p>

<p align="center">
  <img src="docs/showcase/today.png" width="235" alt="Hoy: lo que puedes gastar y en qué se fue">
  <img src="docs/showcase/charges.png" width="235" alt="Calendario con los cobros que vienen y los ya pagados">
  <img src="docs/showcase/wallet.png" width="235" alt="Guía para conectar Apple Wallet">
</p>
<p align="center"><sub>Capturas reales de las pruebas de la app en el simulador, en inglés y con datos inventados.</sub></p>

## Gasta con claridad

Al día contesta una pregunta: **¿cuánto puedo gastar hoy?** Pones tu presupuesto del mes y te da una sola cifra para el día. Se ve como un ticket de papel: fondo oscuro, detalles en latón, letra de máquina y los controles de siempre del iPhone.

- **Hoy puedes gastar.** La cifra sale de tu presupuesto, lo que ya gastaste y los días que faltan.
- **Los cobros, antes de que lleguen.** La renta, las suscripciones y todo lo que se repite viven en una sola lista y en el calendario. Si tienes un presupuesto del mes, lo que falta por cobrarse ya está apartado de lo que puedes gastar hoy.
- **Tu mes de un vistazo.** Míralo como ticket o como calendario, regresa a otros meses y revisa tus gastos por día y por categoría. Lo que pagas en otra moneda va aparte.
- **Anotar cuesta menos.** Los pagos de Wallet se anotan con una automatización de Atajos. El efectivo y lo demás lo anotas tú.
- **A tu manera.** Pon presupuestos, ordena tus formas de pago, deja que recuerde la categoría de cada comercio y pregúntale a Siri cuánto llevas o cuánto te queda.
- **Tus datos son tuyos.** Se guardan en tu iPhone, los puedes exportar en CSV y respaldar con contraseña en la carpeta que elijas. Sincronizar con tu iCloud privado es opcional.

## Cómo se conecta con Apple Wallet

La guía de la app te lleva toque por toque. Se hace una sola vez.

- **iOS 27.** El atajo ya viene armado. Agrégalo a Atajos y crea la automatización que lo corre con cada notificación de Wallet, también en compras en línea.
- **iOS 26.** Crea en Atajos una automatización para los pagos sin contacto y conecta el importe y el comercio con **Registrar gasto**.

Después paga como siempre: Al día anota el gasto en tu iPhone.

Apple no deja que una app cree esta automatización por ti. Al día no se conecta a tu banco, y algún pago puede no llegar: ese lo anotas tú con **+**.

## Cómo funcionan los cobros

Prende **Se repite** en un gasto y dile cómo se anota:

- **Solo.** Para la renta, el efectivo o las transferencias. Al día lo anota en su fecha.
- **Cuando llegue mi pago.** Para tarjetas en Wallet. Al día reconoce el pago y, si no está claro, te pregunta.

Al día no cancela suscripciones. **Dejar de repetir** solo quita el cobro de la app.

## Hecha con tecnología de Apple

| Área | Cómo está hecha |
| --- | --- |
| Interfaz | SwiftUI, controles nativos de iOS y un diseño propio inspirado en un ticket |
| Datos | SwiftData, con sincronización opcional por iCloud privado |
| Automatización | App Intents, Atajos de Apple y Siri |
| Estructura | Los gastos y el presupuesto viven aparte de la interfaz, en `CentavoCore`, con sus pruebas |
| Proyecto y CI | XcodeGen, GitHub Actions, compilación del paquete y de la app, y pruebas de interfaz en el simulador |

## Compilar el código

Necesitas macOS, Xcode 27 y XcodeGen. La app corre en iOS 26 o posterior.

```bash
brew install xcodegen
Tools/verify.sh
```

`verify.sh` revisa el paquete principal, genera el proyecto de iOS y lo compila. En Linux solo se puede revisar el paquete:

```bash
Tools/verify.sh package
```

La firma normal, con iCloud, pide una cuenta de paga de Apple Developer. Con una cuenta gratuita se puede compilar con otros permisos: solo el llavero compartido, sin iCloud ni App Group. Los gastos se quedan en el aparato:

```bash
xcodebuild -scheme Centavo -configuration Release -destination 'platform=iOS,id=<tu iPhone>' -allowProvisioningUpdates DEVELOPMENT_TEAM=<tu equipo> CODE_SIGN_ENTITLEMENTS=Centavo/CentavoGratis.entitlements build
```

Ese cambio de permisos aplica a la app y al widget, que comparten el llavero. La CI revisa el paquete y la compilación en cada cambio a `main` y en cada pull request; las pruebas de interfaz corren en cada cambio a `main`.

## Qué hay en cada carpeta

| Carpeta | Qué tiene |
| --- | --- |
| `Centavo/` | La app, los modelos de SwiftData y los App Intents |
| `Centavo/Theme/` | El sistema de diseño y los elementos visuales compartidos |
| `CentavoWidgets/` | Los widgets |
| `Packages/CentavoCore/` | Dinero, categorías, presupuestos, calendario, CSV y lectura de pagos |
| `docs/` | Decisiones de producto, diseño e investigación |
| `project.yml` | Configuración de XcodeGen |

El producto se llama **Al día**. El repositorio y el proyecto de Xcode conservan su nombre interno, **Centavo**.

<p align="center"><sub>Hecha para todos los días.</sub></p>
