---
sidebar_position: 7
title: Suscripciones
---

# Suscripciones

## Listar y consultar

```bash
ascelerate sub groups <bundle-id>
ascelerate sub list <bundle-id>
ascelerate sub info <bundle-id> <product-id>
```

Los tres comandos aceptan `--json` para obtener una salida legible por máquinas ([convenciones](../guides/automation.md#json-output)); `info` indica la advertencia de precios ausentes con el booleano `hasPricing`.

## Crear, actualizar y eliminar suscripciones

```bash
ascelerate sub create <bundle-id> --name "Monthly" --product-id <product-id> --period ONE_MONTH
ascelerate sub update <bundle-id> <product-id> --name "Monthly Plan"
ascelerate sub delete <bundle-id> <product-id>
```

## Grupos de suscripciones

```bash
ascelerate sub create-group <bundle-id> --name "Premium"
ascelerate sub update-group <bundle-id> --name "Premium Plus"
ascelerate sub delete-group <bundle-id>
```

## Enviar a revisión

```bash
ascelerate sub submit <bundle-id> <product-id>
```

Un producto puede enviarse siempre que tenga una versión pendiente, es decir, una versión en el estado Prepare for Submission, Ready for Review o en un estado de rechazo. Esto incluye los productos aprobados que se han modificado desde su última aprobación. Si no hay ninguna versión pendiente, el comando se detiene antes de enviar ninguna solicitud. `sub info` muestra la versión pendiente cuando la hay.

## Localizaciones de suscripciones

```bash
ascelerate sub localizations view <bundle-id> <product-id>
ascelerate sub localizations export <bundle-id> <product-id>
ascelerate sub localizations import <bundle-id> <product-id> --file sub-de.json
```

## Localizaciones de grupos

```bash
ascelerate sub group-localizations view <bundle-id>
ascelerate sub group-localizations export <bundle-id>
ascelerate sub group-localizations import <bundle-id> --file group-de.json
```

Los comandos de importación crean automáticamente, previa confirmación, los idiomas que faltan, de modo que puede añadir idiomas nuevos sin pasar por App Store Connect.

## Precios

Los precios de las suscripciones se definen por país o región. A diferencia de las compras dentro de la app, no existe la equiparación automática: cada país o región al que quiera ponerle precio necesita su propio registro. La CLI fija el precio en un único país o región, o bien lo extiende a todos usando los niveles de precio equivalentes de Apple en cada moneda local.

```bash
# Mostrar los precios actuales por país o región (avisa si no hay ninguno)
ascelerate sub pricing show <bundle-id> <product-id>

# Mostrarlos en JSON (precio, moneda, fecha de inicio e indicador de precio conservado por país o región)
ascelerate sub pricing show <bundle-id> <product-id> --json

# Listar los niveles de precio disponibles en un país o región
ascelerate sub pricing tiers <bundle-id> <product-id> --territory USA

# Fijar el precio en un único país o región
ascelerate sub pricing set <bundle-id> <product-id> --price 4.99 --territory USA

# Extender un precio a todos los países o regiones (un POST por país o región)
ascelerate sub pricing set <bundle-id> <product-id> --price 4.99 --equalize-all-territories
```

### Cambios de precio y suscriptores actuales

Apple trata de forma distinta los cambios de precio para los suscriptores actuales según su sentido. `sub pricing set` pide a Apple que compare el precio nuevo con el actual en cada país o región afectado, para cada número de plazas (así cuentan también los tramos por volumen), y aplica el comportamiento adecuado:

- **Bajada**: los suscriptores actuales pasan automáticamente al precio más bajo. En modo interactivo se muestra una advertencia y se pide confirmación. En modo `--yes` debe añadir `--confirm-decrease` para confirmar el impacto en los ingresos; `--yes` por sí solo no basta.
- **Subida**: debe elegir explícitamente qué ocurre con los suscriptores actuales. El comando falla si no se indica una de estas opciones:
  - `--preserve-current`: mantiene a los suscriptores actuales con su precio anterior
  - `--no-preserve-current`: aplica el nuevo precio a los suscriptores actuales (tras el periodo de notificación de Apple)
- **País o región nuevo** (sin precio previo): no hay suscriptores actuales, así que no hace falta ninguna de estas opciones.
- **Sin cambios**: se omite sin aviso.
- **Mixto** (precio actual con tramos por volumen): más alto para algunos números de plazas y más bajo para otros. Los suscriptores actuales pasan al precio nuevo en su próxima renovación, como en una bajada; en modo `--yes`, añada `--confirm-decrease`.

Un precio definido con `sub pricing set` o `import` no tiene tramos por volumen, así que termina los tramos del precio actual en ese país o región; el resumen lo advierte. Para conservarlos, use [`sub pricing volume-set`](#volume-pricing).

Las mismas reglas se aplican en conjunto con `--equalize-all-territories`. Si el cambio supone una subida en alguno de los países o regiones, la opción sobre el precio actual es obligatoria para todos ellos. Si alguno supone una bajada en modo `--yes`, `--confirm-decrease` es obligatoria.

```bash
# Subida de precio global habitual: de 4,99 $ a 9,99 $ en todos los países o regiones,
# manteniendo a los suscriptores actuales con el precio anterior
ascelerate sub pricing set myapp com.example.monthly \
  --price 9.99 --territory USA --equalize-all-territories \
  --preserve-current
```

### Copiar precios entre productos

```bash
# Exportar a JSON el precio actual de cada país o región
ascelerate sub pricing export <bundle-id> <product-id> --output prices.json

# Aplicarlo a otra suscripción, de la misma app o de otra
ascelerate sub pricing import <other-bundle-id> <other-product-id> --file prices.json
```

El archivo guarda los precios para el cliente con el código de cada país o región como clave (los precios conservados para suscriptores actuales y los programados para el futuro no se exportan). Al importar, cada precio se busca por su precio para el cliente entre los niveles de precio de la suscripción *de destino*, de modo que el mismo archivo sirve para distintos productos y apps. La importación solo modifica los países o regiones incluidos en el archivo, omite los que ya tienen el precio indicado y aplica las mismas reglas de seguridad para subidas y bajadas que `set`, incluidas `--preserve-current`/`--no-preserve-current` y `--confirm-decrease`.

Todos los precios que no son un nivel del destino se muestran a la vez, con sus niveles más cercanos, y no se envía nada; con `--snap`, cada uno de esos precios toma en su lugar el nivel más cercano (el más barato si dos están igual de cerca), y los precios ajustados se muestran antes de confirmar. Los precios deben ser números simples, como `4.99` (o `4,99` con coma decimal); cualquier otra cosa (`1,300`, `1e2`, `-1`) se rechaza al leer el archivo, con todos esos precios indicados, antes de enviar ninguna solicitud.

Los errores transitorios de App Store Connect (HTTP 429/5xx) durante las escrituras en varios países o regiones se reintentan automáticamente: primero en el momento, con esperas crecientes, y después en una segunda pasada al final de la ejecución. Los países o regiones que siguen fallando aparecen en el informe final y el comando termina con un código distinto de cero. Si vuelve a ejecutar el mismo comando, solo se reintentan esos, ya que los países o regiones ya actualizados se omiten por no tener cambios.

### Eliminar un precio programado {#remove-a-planned-price}

Cada país o región admite un solo precio programado a la vez. Para cambiar un precio programado, elimínelo primero:

```bash
ascelerate sub pricing cancel <bundle-id> <product-id> --territories USA,TUR
ascelerate sub pricing cancel <bundle-id> <product-id> --territories all --start-date 2027-03-01
```

Un precio fijado para ahora sustituye el precio programado del país o región, que la confirmación indica. Un precio con fecha para un país o región que ya tiene otro programado se rechaza antes de enviar nada; uno que ya tiene el mismo precio programado ese día se omite, de modo que un cambio con fecha puede volver a ejecutarse tras un fallo parcial.

Un precio que ya está vigente no se puede eliminar: programe uno posterior en su lugar.

## Varias plazas y precios por volumen {#multiseat-and-volume-pricing}

Las organizaciones pueden comprar una suscripción con renovación automática para varias personas a través de Apple Business Manager y Apple School Manager, y los clientes del App Store pueden comprar plazas e invitar a otras personas (quién gestiona esas invitaciones es un ajuste de la app: [invitaciones de compras en grupo](apps.md#group-purchase-invitations)). La compra de varias plazas está activada de forma predeterminada en todas las suscripciones con renovación automática, en los tres mercados.

```bash
# Ver
ascelerate sub multiseat <bundle-id> <product-id>

# Ofrecerla solo en el App Store y a través de Apple Business Manager
ascelerate sub multiseat <bundle-id> <product-id> --markets app-store,apple-business

# Solo plazas individuales
ascelerate sub multiseat <bundle-id> <product-id> --enabled false
```

Al desactivarla se detienen las nuevas compras de varias plazas; las existentes se siguen renovando con su número de plazas, pero no pueden añadir más.

### Precios por volumen {#volume-pricing}

Los precios por volumen ofrecen un precio por plaza más bajo en las compras grandes. Un precio admite hasta cuatro tramos por volumen además de la plaza individual, cada uno a partir de un número de plazas (2 o más) y cada uno más barato por plaza que el anterior. Cada plaza cuesta el precio de su propio tramo: con 9,99 por una plaza, `2:8.99` y `10:7.99`, doce plazas cuestan 9,99 + 8 × 8,99 + 3 × 7,99.

```bash
# Los tramos de los precios vigentes y programados
ascelerate sub pricing volume <bundle-id> <product-id>
ascelerate sub pricing volume <bundle-id> <product-id> --territory USA --json

# Tramos sobre el precio actual de una plaza en Estados Unidos, desde el 1 de marzo
ascelerate sub pricing volume-set <bundle-id> <product-id> --tiers 2:8.99,10:7.99 --start-date 2027-03-01

# Un nuevo precio por plaza con tramos, que Apple convierte a todos los demás países o regiones
ascelerate sub pricing volume-set <bundle-id> <product-id> --price 9.99 --tiers 2:8.99,10:7.99,50:6.99 \
  --equalize-all-territories --start-date 2027-03-01 --no-preserve-current

# Quitar los tramos de un precio vigente: un precio posterior para cualquier número de plazas
ascelerate sub pricing volume-set <bundle-id> <product-id> --tiers none --start-date 2027-03-01
```

Antes de guardar nada, Apple compara en cada país o región el precio nuevo con el actual para cada número de plazas, y el resumen muestra el resultado. Una subida requiere `--preserve-current` (los suscriptores actuales conservan su precio) o `--no-preserve-current` (pasan al nuevo tras el aviso de Apple), como `sub pricing set`. Una bajada, o un precio más alto para algunos números de plazas y más bajo para otros, se aplica a los suscriptores actuales en su próxima renovación; con `--yes`, añada `--confirm-decrease`. Los países o regiones sin cambios se omiten.

Un precio y sus tramos se guardan juntos y no se pueden editar: para cambiar uno programado, elimínelo con `sub pricing cancel` y vuelva a programarlo. Mientras una suscripción tenga un precio con tramos, programado o vigente, las páginas web de App Store Connect no pueden cambiar sus precios, incluidos los precios conservados; para recuperar esa posibilidad, elimine el precio programado o sustituya el vigente por un precio sin tramos. Los precios por volumen solo se aplican al plan de pago por adelantado.

## Disponibilidad

Cada suscripción tiene su propia disponibilidad por país o región, independiente de la de la app. De forma predeterminada, una suscripción hereda los países o regiones de su app; en cuanto ejecuta `sub availability` con cambios, la suscripción pasa a tener una lista propia.

```bash
# Ver los países o regiones actuales de la suscripción
ascelerate sub availability <bundle-id> <product-id>

# Editar la lista de países o regiones (cada edición sustituye la lista completa)
ascelerate sub availability <bundle-id> <product-id> --add CHN,RUS
ascelerate sub availability <bundle-id> <product-id> --remove ITA
ascelerate sub availability <bundle-id> <product-id> --available-in-new-territories true
ascelerate sub availability <bundle-id> <product-id> --plan monthly --add DEU,FRA

# Retirarlo de la venta y volver a venderlo
ascelerate sub availability <bundle-id> <product-id> --remove all
ascelerate sub availability <bundle-id> <product-id> --add all --available-in-new-territories true
```

`--add` y `--remove` en un producto sin lista propia parten de los países o regiones de la app, así que el producto los conserva.

`--remove all` (o `--remove-from-sale`) retira el producto de la venta, como **Remove from Sale** en App Store Connect, y desactiva también los países o regiones nuevos, salvo que indique `--available-in-new-territories true`. Un producto aprobado pasa entonces al estado «Developer Removed from Sale», y `apps review submit` lo deja fuera aunque tenga cambios pendientes de revisión. `--add all` vuelve a venderlo en los países o regiones de la app. No se permite quitar los últimos países o regiones por sus códigos. Con `--plan monthly`, indique los países o regiones que quiera añadir; `--add all` solo sirve para el plan de pago por adelantado. Con `--plan`, `--remove all` retira de la venta solo ese plan; el otro se sigue vendiendo.

Las suscripciones anuales también pueden venderse como **mensuales con compromiso de 12 meses** (facturadas cada mes; no disponible en Estados Unidos ni en Singapur). Ese plan de facturación tiene su propia lista de países o regiones: añada `--plan monthly` para verla o editarla. Sin `--plan`, el comando gestiona el plan habitual de pago por adelantado.

## Ofertas introductorias

Las ofertas introductorias se dirigen a **suscriptores nuevos**: pruebas gratuitas y descuentos de bienvenida.

```bash
ascelerate sub intro-offer list <bundle-id> <product-id>

# Prueba gratuita (sin precio; --periods y --duration fijan la duración de la prueba)
ascelerate sub intro-offer create <bundle-id> <product-id> \
  --mode FREE_TRIAL --duration ONE_WEEK --periods 1 --territories all

# Descuento de pago por uso (3 meses a 0,99 $/mes, solo en EE. UU.)
ascelerate sub intro-offer create <bundle-id> <product-id> \
  --mode PAY_AS_YOU_GO --duration ONE_MONTH --periods 3 \
  --territories USA --price 0.99

# Actualizar solo la fecha de finalización (el resto de campos requiere eliminar y volver a crear)
ascelerate sub intro-offer update <bundle-id> <product-id> <offer-id> --end-date 2026-12-31

ascelerate sub intro-offer delete <bundle-id> <product-id> <offer-id>
```

Modos: `FREE_TRIAL`, `PAY_AS_YOU_GO`, `PAY_UP_FRONT`. `--territories` es obligatoria: códigos de países o regiones como `USA,TUR`, o `all`. Apple guarda una oferta por país o región, y ascelerate las crea en una sola solicitud; omite los países o regiones donde la oferta se solaparía con una existente o que ya tienen una oferta futura. El `--price` de una oferta de pago está en la moneda del primer país o región; los demás reciben el precio equivalente de Apple. `--price` es obligatoria en los dos modos de pago y no se admite con `FREE_TRIAL`.

## Ofertas promocionales

Las ofertas promocionales se dirigen a **suscriptores actuales** y suelen usarse en flujos de venta adicional dentro de la app. Para que los clientes puedan canjearla, el código de la oferta (el valor de `--code`) debe incluirse en una carga firmada que su servidor genera en tiempo de ejecución.

```bash
ascelerate sub promo-offer list <bundle-id> <product-id>
ascelerate sub promo-offer info <bundle-id> <product-id> <offer-id>

# Crear: mismo esquema de un único país o región, o --equalize-all-territories
ascelerate sub promo-offer create <bundle-id> <product-id> \
  --name "Loyalty 50%" --code LOYALTY50 \
  --mode PAY_AS_YOU_GO --duration ONE_MONTH --periods 3 \
  --price 4.99 --territory USA --equalize-all-territories

# Actualizar solo los precios (el resto de campos requiere eliminar y volver a crear)
ascelerate sub promo-offer update <bundle-id> <product-id> <offer-id> \
  --price 5.99 --equalize-all-territories

ascelerate sub promo-offer delete <bundle-id> <product-id> <offer-id>
```

Una prueba gratuita (`--mode FREE_TRIAL`) no lleva `--price`: se ofrece en `--territory`, o en todos los territorios en los que la suscripción tiene precio con `--equalize-all-territories`. Hasta esta versión `--price` era obligatorio aquí, así que un script que lo pase para una prueba gratuita falla hasta que se quite la opción.

## Mensajes y ofertas de retención

Cuando un suscriptor va a cancelar desde los ajustes de suscripción del App Store, el App Store puede mostrarle un **mensaje de retención**: un encabezado y un texto en su idioma, una imagen opcional y ofertas para quedarse. Un mensaje pertenece a la app y pasa por App Review. Cada suscripción muestra un mensaje y, en él, las **ofertas de retención** que elija.

```bash
ascelerate sub retention-message list <bundle-id>
ascelerate sub retention-message info <bundle-id> "Stay with us"
ascelerate sub retention-message create <bundle-id> --name "Stay with us" \
  --locale en-US --header "Before you go" --body "Your plan gets new features every month."
ascelerate sub retention-message localizations set <bundle-id> "Stay with us" \
  --locale es-ES --header "Antes de irse" --body "Su plan recibe nuevas funciones cada mes."
ascelerate sub retention-message image upload <bundle-id> "Stay with us" ./retention.png
ascelerate sub retention-message submit <bundle-id> "Stay with us"
ascelerate sub retention-message new-version <bundle-id> "Stay with us"

# Ofertas de retención y, después, el mensaje y las ofertas que muestra una suscripción
ascelerate sub retention-offer create <bundle-id> <product-id> \
  --name "Half off" --offer-id stay.half --mode PAY_AS_YOU_GO --duration ONE_MONTH --periods 3 \
  --paid-months 6 --wait-months 12 --price 4.99 --territories all
ascelerate sub retention-offer update <bundle-id> <product-id> stay.half --paid-months 3
ascelerate sub retention-message assign <bundle-id> <product-id> "Stay with us" --offers stay.half
```

- **Texto e imagen:** el encabezado admite 66 caracteres y el texto 144. La imagen es 16:9 sin transparencia: 3840×2160 (PNG o JPEG) o 5244×2950 (PNG), una por versión.
- **Versiones:** un mensaje tiene una sola versión sin publicar a la vez. Cuando App Review la tiene, `new-version` inicia la siguiente. `submit` añade el mensaje al envío en borrador; envíelo con `apps review submit`.
- **Quién recibe una oferta:** los suscriptores que han pagado al menos `--paid-months` meses (1–24, 36, 48 o 60) y, con `--wait-months`, cuya última oferta fue hace 2–24 meses. Solo estos dos datos cambian tras crear una oferta, y una espera no se puede quitar una vez fijada.
- **Precios:** el `--price` de una oferta de pago corresponde al primer país o región de `--territories`; los demás reciben el precio equivalente de Apple. Una prueba gratuita no lleva precio. `--plan monthly` se dirige al plan de pago mensual de una suscripción anual (pago por adelantado de forma predeterminada).

## Códigos de oferta

Los códigos de oferta son códigos canjeables para suscripciones y los hay de dos tipos:

- **Códigos de un solo uso**: Apple genera N códigos únicos en un lote (de forma asíncrona). Cada uno solo puede canjearse una vez.
- **Códigos personalizados**: una cadena que define el desarrollador y que puede canjearse N veces.

```bash
ascelerate sub offer-code list <bundle-id> <product-id>
ascelerate sub offer-code info <bundle-id> <product-id> <offer-code-id>

# Crear un código de oferta (con todos los atributos propios de una oferta)
ascelerate sub offer-code create <bundle-id> <product-id> \
  --name "Launch Free Month" \
  --eligibility NEW \
  --offer-eligibility STACK_WITH_INTRO_OFFERS \
  --mode FREE_TRIAL --duration ONE_MONTH --periods 1 \
  --territory USA --equalize-all-territories

ascelerate sub offer-code toggle <bundle-id> <product-id> <offer-code-id> --active false   # desactivarlo es definitivo

# Generar códigos de un solo uso (asíncrono)
ascelerate sub offer-code gen-codes <bundle-id> <product-id> <offer-code-id> \
  --count 500 --expires 2026-12-31

# Obtener los códigos una vez completada la generación
ascelerate sub offer-code view-codes <one-time-use-batch-id> --output codes.txt

# Añadir un código personalizado definido por el desarrollador
ascelerate sub offer-code add-custom-codes <bundle-id> <product-id> <offer-code-id> \
  --code SUBPROMO --count 1000 --expires 2026-12-31
```

Una prueba gratuita (`--mode FREE_TRIAL`) no lleva `--price`: se ofrece en `--territory`, o en todos los territorios en los que la suscripción tiene precio con `--equalize-all-territories`. Hasta esta versión `--price` era obligatorio aquí, así que un script que lo pase para una prueba gratuita falla hasta que se quite la opción.

Requisitos de los clientes para los códigos de oferta de suscripciones: `NEW`, `EXISTING`, `EXPIRED`. Compatibilidad con la oferta introductoria: `STACK_WITH_INTRO_OFFERS` o `REPLACE_INTRO_OFFERS`.

## Enviar un grupo de suscripciones a revisión

Los grupos de suscripciones se revisan junto con la siguiente versión de la app. `sub submit-group` es el equivalente de `sub submit` para grupos.

```bash
ascelerate sub submit-group <bundle-id>
```

El grupo necesita su propia versión pendiente (por ejemplo, localizaciones del grupo modificadas); de lo contrario, el comando se detiene antes de enviar ninguna solicitud.

## Imágenes promocionales

Suba las imágenes promocionales que se muestran junto a la suscripción en el App Store.

```bash
ascelerate sub images list <bundle-id> <product-id>
ascelerate sub images upload <bundle-id> <product-id> ./hero.png
ascelerate sub images delete <bundle-id> <product-id> <image-id>
```

## Captura de pantalla para App Review

Cada suscripción puede tener como máximo una captura de pantalla para App Review. Apple rechaza una segunda, así que `upload` se detiene si el producto ya tiene una: elimínela primero con `review-screenshot delete`.

```bash
ascelerate sub review-screenshot view <bundle-id> <product-id>
ascelerate sub review-screenshot upload <bundle-id> <product-id> ./review.png
ascelerate sub review-screenshot delete <bundle-id> <product-id>
```

Las subidas de imágenes y capturas siguen el proceso de subida de archivos de Apple en tres pasos (reserva, PUT de los fragmentos y confirmación con MD5). La CLI realiza los tres pasos con una sola llamada a `upload`.

## Ofertas de recuperación

Las ofertas de recuperación son para quienes tienen una suscripción finalizada: el App Store les ofrece un descuento o tiempo gratis para volver, desde una fecha de inicio hasta una fecha de finalización opcional. Solo una suscripción aprobada puede tenerlas.

```bash
ascelerate sub win-back-offer list <bundle-id> <product-id>
ascelerate sub win-back-offer info <bundle-id> <product-id> comeback.half
ascelerate sub win-back-offer create <bundle-id> <product-id> \
  --name "Come back" --offer-id comeback.half --mode PAY_AS_YOU_GO --duration ONE_MONTH --periods 3 \
  --since-months 3-12 --paid-months 6 --end-date 2027-01-31 --priority high --promote \
  --price 4.99 --territories all
ascelerate sub win-back-offer update <bundle-id> <product-id> comeback.half --since-months 2-24 --end-date 2027-03-31
ascelerate sub win-back-offer delete <bundle-id> <product-id> comeback.half
```

- **Quién recibe una oferta:** quienes tienen una suscripción que finalizó hace `--since-months` meses (un intervalo, de 1–23 a 2–24 meses), que pagaron al menos `--paid-months` meses (1–24, 36, 48 o 60) y, con `--wait-months`, cuya última oferta fue hace 2–24 meses.
- **Fechas:** empieza el `--start-date` (como pronto mañana, y mañana de forma predeterminada) y, con `--end-date`, termina al menos 3 días después.
- **En el App Store:** `--priority high` la coloca antes que otras ofertas; `--promote` permite que el App Store la promocione con recursos que genera Apple.
- **Precios:** como en las ofertas de retención, `--price` corresponde al primer país o región de `--territories` y los demás reciben el precio equivalente de Apple; una prueba gratuita no lleva precio. Una oferta `PAY_AS_YOU_GO` dura el periodo de la propia suscripción (`ONE_YEAR` en una anual).
- **Cambios:** se pueden cambiar los requisitos, las fechas, la prioridad y la promoción; para lo demás, elimine la oferta y vuelva a crearla.

## Más opciones

Opciones que los ejemplos anteriores no muestran:

- `sub create` `--group`, `--group-level`, `--review-note`, `--family-sharable`: el grupo (nombre o ID; se pregunta si hay varios), el nivel dentro de él (1 es el más alto), la nota para App Review y En familia (una vez activado, no se puede desactivar)
- `sub update` `--group-level`, `--review-note`, `--family-sharable`: lo mismo, para cambiarlo (En familia solo se puede activar)
- `sub update-group|delete-group|submit-group|group-localizations` `--group`: el grupo por nombre o ID: necesario con --yes cuando la app tiene varios
- `sub localizations import|group-localizations import` `--verbose`: mostrar las respuestas de Apple
- `sub availability` `--verbose`: mostrar los países y regiones por su nombre
- `sub offer-code create` `--auto-renew`, `--no-auto-renew`: si la suscripción se renueva tras la oferta (por defecto, lo que decida Apple)
- `sub offer-code gen-codes` `--environment`: PRODUCTION (por defecto) o SANDBOX
- `sub retention-message submit` `--platform`: la plataforma del envío (si no se indica, la única de la app o la que tiene una versión en preparación)
