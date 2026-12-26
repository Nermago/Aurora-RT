# Aurora RT

Shader para **Minecraft Bedrock con RTX** (Windows). Se aplica **encima de un preset de BetterRTX** y le agrega:

- Cielo propio con **nubes volumétricas 3D** (se ven desde abajo y desde arriba, sombras de nubes).
- **Destello y lens flare del sol**; sol y luna **redondos** (al amanecer y al atardecer el sol se ve más grande y anaranjado).
- **Agua más transparente** con olas que se cruzan y chocan entre sí, y brillitos del sol.
- **Lluvia**: suelo mojado, **charcos** que reflejan el cielo y las nubes, gotas en el agua y **relámpagos**.
- **Luz en la mano**: antorchas, faroles (también los de cobre y de almas), fogatas, vara del End, piedra luminosa, ranaluz, calabaza iluminada, velas y más alumbran a tu alrededor con su color, en primera y en tercera persona.
- **Arcoíris** cuando llueve de día y **auroras boreales** de noche en biomas nevados (con el Aurora Pack).
- **Nubes reflejadas** en el agua y en los bloques lisos.
- **El End renovado**: agujero negro gigante animado con su disco brillante, nebulosa y planetas reales con sus lunas.
- Portal del End con estrellas.

La luz y las sombras las hace el RTX original (o el preset de BetterRTX que tengas). Aurora RT solo cambia el último paso de la imagen y pone todo lo de arriba encima.

> **English below.**

## Galería / Gallery

### Bloques y reflejos / Blocks and reflections

<table>
<tr>
<td align="center" width="33%"><img src="imagenes/bloques.gif" alt="Paseo por los bloques / Walking by the blocks"><br>Paseo por los bloques / Walking by the blocks</td>
<td align="center" width="33%"><img src="imagenes/bloques-de-frente.jpg" alt="Los bloques de frente / Block display"><br>Los bloques de frente / Block display</td>
<td align="center" width="33%"><img src="imagenes/reflejo.jpg" alt="Mi reflejo en el bloque de oro / My reflection in the gold block"><br>Mi reflejo en el bloque de oro / My reflection in the gold block</td>
</tr>
</table>

### Día y noche / Day and night

<table>
<tr>
<td align="center" width="50%"><img src="imagenes/dia-a-noche.gif" alt="De día a noche / Day to night"><br>De día a noche / Day to night</td>
<td align="center" width="50%"><img src="imagenes/noche-a-dia.gif" alt="De noche a día / Night to day"><br>De noche a día / Night to day</td>
</tr>
</table>

### Auroras boreales / Northern lights

<table>
<tr>
<td align="center"><img src="imagenes/aurora-boreal.gif" alt="Auroras boreales de noche / Northern lights at night"><br>Auroras boreales de noche / Northern lights at night</td>
</tr>
</table>

### Nubes 3D / 3D clouds

<table>
<tr>
<td align="center" width="50%"><img src="imagenes/nubes-desde-abajo.jpg" alt="Desde abajo / From below"><br>Desde abajo / From below</td>
<td align="center" width="50%"><img src="imagenes/nubes-desde-arriba.jpg" alt="Desde muy arriba / From high above"><br>Desde muy arriba / From high above</td>
</tr>
</table>

### Agua y aldea / Water and village

<table>
<tr>
<td align="center" width="33%"><img src="imagenes/agua-y-hojas.gif" alt="Agua y hojas que caen / Water and falling leaves"><br>Agua y hojas que caen / Water and falling leaves</td>
<td align="center" width="33%"><img src="imagenes/aldeanos-golems-vacas.jpg" alt="Aldeanos, golems y vacas / Villagers, golems and cows"><br>Aldeanos, golems y vacas / Villagers, golems and cows</td>
<td align="center" width="33%"><img src="imagenes/fuente-y-campana.jpg" alt="La fuente y la campana / Fountain and bell"><br>La fuente y la campana / Fountain and bell</td>
</tr>
</table>

### Lluvia / Rain

<table>
<tr>
<td align="center" width="50%"><img src="imagenes/lluvia-empieza.gif" alt="Se extienden las nubes y los charcos / Clouds and puddles spread"><br>Se extienden las nubes y los charcos / Clouds and puddles spread</td>
<td align="center" width="50%"><img src="imagenes/gotas.gif" alt="Gotas en los charcos / Raindrops on puddles"><br>Gotas en los charcos / Raindrops on puddles</td>
</tr>
<tr>
<td align="center" width="50%"><img src="imagenes/lluvia-se-va.gif" alt="Se van las nubes y los charcos / Clouds and puddles fade"><br>Se van las nubes y los charcos / Clouds and puddles fade</td>
<td align="center" width="50%"><img src="imagenes/arcoiris.jpg" alt="Arcoíris / Rainbow"><br>Arcoíris / Rainbow</td>
</tr>
</table>

### El End / The End

<table>
<tr>
<td align="center" width="50%"><img src="imagenes/end-agujero-negro.jpg" alt="Agujero negro / Black hole"><br>Agujero negro / Black hole</td>
<td align="center" width="50%"><img src="imagenes/end-nebulosa.jpg" alt="Nebulosa / Nebula"><br>Nebulosa / Nebula</td>
</tr>
<tr>
<td align="center" width="50%"><img src="imagenes/end-jupiter.jpg" alt="Júpiter y sus lunas / Jupiter and its moons"><br>Júpiter y sus lunas / Jupiter and its moons</td>
<td align="center" width="50%"><img src="imagenes/end-saturno.jpg" alt="Saturno / Saturn"><br>Saturno / Saturn</td>
</tr>
<tr>
<td align="center" width="50%"><img src="imagenes/end-tierra.jpg" alt="La Tierra / Earth"><br>La Tierra / Earth</td>
<td align="center" width="50%"><img src="imagenes/end-dragon.jpg" alt="El dragón y las torres / The dragon and the towers"><br>El dragón y las torres / The dragon and the towers</td>
</tr>
</table>

## Instalación (fácil)

Descarga **Aurora_RT.zip** de la sección *Releases*, descomprímelo y haz doble clic en `Instalar_Aurora_RT.bat`.

- Necesitas Minecraft Bedrock para Windows con trazado de rayos y **Python 3** ([python.org](https://www.python.org/)).
- **Preset opcional:** si tienes instalado un preset de BetterRTX (desde [bedrock.graphics](https://bedrock.graphics)), Aurora RT se pone encima de él. Si no, se pone encima del RTX original. También puedes poner un `.rtpack` junto al instalador.
- **Importante: apaga las nubes del juego.** En Minecraft: *Ajustes > Video > **Renderizar nubes*** (desactivado). Aurora RT dibuja sus propias nubes; si dejas las del juego, se ven las dos encimadas.
- El instalador no trae pack de texturas: usa el que quieras, o el nuestro (abajo).
- Si cambias de preset, o si Minecraft se actualiza o la app de Xbox lo "repara", vuelve a correr el instalador.

### Si Windows o tu antivirus muestran un aviso

Windows o tu antivirus pueden marcar el instalador como sospechoso o como virus. **No es un virus, es un falso positivo**: el instalador es un script (`.bat` y PowerShell) sin firma digital que pide permiso de administrador y cambia archivos de Minecraft, y eso les parece raro.

- Todo el código se puede leer: el instalador está en `archivos\aurora.ps1` y el shader, en este repositorio.
- Descárgalo solo desde los *Releases* de esta página.
- No hace falta apagar el antivirus. Si sale "Windows protegió su PC", pulsa **Más información > Ejecutar de todas formas**.

## Pack de texturas: Aurora Pack (opcional)

Metales, minerales, agua, niebla y hojas con viento, hecho para RTX y para Aurora RT. Descarga **Aurora_Pack.mcpack** de los [*Releases*](https://github.com/Nermago/Aurora-RT/releases), dale doble clic (Minecraft lo importa solo) y actívalo en *Ajustes > Recursos globales*. En su engranaje puedes activar o desactivar las hojas con viento.

## Preset recomendado: Aurora RT – Luz

Aurora RT se ve mejor encima de nuestro preset de BetterRTX: [Aurora RT - Luz en bedrock.graphics](https://bedrock.graphics/community/aurora-rt-luz-298a6d) (en revisión por sus moderadores). También puedes armarlo tú con los ajustes: Solo compartimos **los ajustes** (no el código de BetterRTX); la página de BetterRTX arma el preset en tu PC:

1. Descarga [`preset/Aurora RT - Luz.json`](preset/Aurora%20RT%20-%20Luz.json).
2. Entra a [bedrock.graphics/creator](https://bedrock.graphics/creator), pulsa **Import from .rtpack** y elige ese archivo.
3. Ve a **Export → Build Preset → Install** (con Minecraft cerrado).
4. Corre el instalador de Aurora RT para ponerlo encima.

## Compilar tú mismo

Aurora RT no incluye archivos de BetterRTX ni de Microsoft: se compila **encima de tu propio preset**.

1. Instala [Python 3](https://www.python.org/).
2. Baja [DirectX Shader Compiler](https://github.com/microsoft/DirectXShaderCompiler/releases) y pon `dxc.exe`, `dxcompiler.dll` y `dxil.dll` en `herramientas\`.
3. Abre tu `.rtpack` (es un .zip) y copia su `RTXStub.material.bin` a `shader\tu_betterrtx\`.
4. Haz doble clic en `herramientas\Compilar_Aurora.bat` (tarda unos minutos).
5. El resultado queda en `salida\RTXStub.material.bin`. Instálalo igual que un preset de BetterRTX, reemplazando su `RTXStub.material.bin`.

## Ajustes

Todo se ajusta con `#define AR_...` en `shader/RTXStub/shaders/CopyToFinal.hlsl` y `Include/Renderer.hlsl` (altura y cobertura de las nubes, fuerza del destello, arcoíris, auroras, etc.).

## Créditos

Ver [CREDITOS.md](CREDITOS.md). Licencia MIT (ver [LICENSE](LICENSE)).

---

# Aurora RT (English)

A shader for **Minecraft Bedrock RTX** (Windows). It runs **on top of a BetterRTX preset** and adds:

- Custom sky with **3D volumetric clouds** (visible from below and above, with cloud shadows).
- **Sun glare and lens flare**; **round** sun and moon (bigger and more orange at sunrise and sunset).
- **Clearer water** with waves that cross and collide, plus sun glints.
- **Rain**: wet ground, **puddles** reflecting the sky and clouds, raindrops on water and **lightning**.
- **Held light**: torches, lanterns (copper and soul too), campfires, end rods, glowstone, froglights, jack o'lanterns, candles and more light up your surroundings in their own color, in first and third person.
- **Rainbows** in daytime rain and **northern lights** at night in snowy biomes (with the Aurora Pack).
- **Clouds reflected** in water and smooth blocks.
- **A new End**: huge animated black hole with its glowing disk, nebula and real planets with their moons.
- End portal filled with stars.

Lighting and shadows come from vanilla RTX (or your BetterRTX preset). Aurora RT only replaces the final image pass and adds everything above on top.

See the [gallery](#galería--gallery) for pictures and GIFs.

## Install (easy)

Download **Aurora_RT.zip** from *Releases*, unzip it and double-click `Instalar_Aurora_RT.bat`. You need Minecraft Bedrock for Windows with ray tracing and **Python 3**. If you have a BetterRTX preset installed (from bedrock.graphics), Aurora RT goes on top of it; otherwise it goes on top of vanilla RTX. **Important: turn off the game's clouds** (*Settings > Video > **Render Clouds***). Aurora RT draws its own clouds; leaving the game's on shows both at once. The installer does not include a texture pack: use any pack you like, or ours (below). Run the installer again after changing presets or after a Minecraft update.

### If Windows or your antivirus shows a warning

Windows or your antivirus may flag the installer as suspicious or as a virus. **It is not a virus, it is a false positive**: the installer is an unsigned script (`.bat` and PowerShell) that asks for administrator permission and changes Minecraft files. All the code is readable (`archivos\aurora.ps1` and this repository). Download it only from this page's *Releases*. There is no need to turn off your antivirus. If "Windows protected your PC" appears, click **More info > Run anyway**.

## Texture pack: Aurora Pack (optional)

Metals, ores, water, fog and leaves moving in the wind, made for RTX and Aurora RT. Download **Aurora_Pack.mcpack** from [*Releases*](https://github.com/Nermago/Aurora-RT/releases), double-click it (Minecraft imports it) and enable it in *Settings > Global Resources*. Use its gear icon to turn the moving leaves on or off.

## Recommended preset: Aurora RT – Light

Aurora RT looks best on top of our BetterRTX preset: [Aurora RT - Luz on bedrock.graphics](https://bedrock.graphics/community/aurora-rt-luz-298a6d) (pending review). You can also build it yourself. We only share **the settings** (no BetterRTX code): download [`preset/Aurora RT - Luz.json`](preset/Aurora%20RT%20-%20Luz.json), open [bedrock.graphics/creator](https://bedrock.graphics/creator), click **Import from .rtpack**, pick the file, then **Export → Build Preset → Install**. Then run the Aurora RT installer.

## Build it yourself

Aurora RT ships no BetterRTX or Microsoft files. It is compiled **on top of your own preset**:

1. Install [Python 3](https://www.python.org/).
2. Get [DirectX Shader Compiler](https://github.com/microsoft/DirectXShaderCompiler/releases) and put `dxc.exe`, `dxcompiler.dll` and `dxil.dll` in `herramientas\`.
3. Open your `.rtpack` (it is a .zip) and copy its `RTXStub.material.bin` into `shader\tu_betterrtx\`.
4. Double-click `herramientas\Compilar_Aurora.bat` (takes a few minutes).
5. Output: `salida\RTXStub.material.bin`. Install it like a BetterRTX preset, replacing its `RTXStub.material.bin`.

## Credits

See [CREDITOS.md](CREDITOS.md). MIT License (see [LICENSE](LICENSE)).
