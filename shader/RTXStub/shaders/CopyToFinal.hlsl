#include "Include/Renderer.hlsl"
#include "Include/Util.hlsl"
#include "Include/ArDenoise.hlsl"

// =====================================================================================
// Aurora RT - pase final (CopyToFinal). Se aplica encima de un preset de BetterRTX.
// Todo lo demas es el RTX original del juego (luz, sombras, oscuridad, luz rebotada, limpieza).
// Este ultimo paso toma la imagen terminada del juego y le pone encima lo de Aurora:
//   - mundo normal: cielo propio con nubes volumetricas (solo donde se ve cielo), rayos de sol, destello del sol
//   - v70: el sol y la luna del juego ya no tapan el cielo con un cuadro: se dibujan con el cielo de Aurora
//   - v70: charcos con reflejo y suelo mojado cuando llueve (encima de la imagen del juego)
//   - End: se dibuja completo con Aurora (agujero negro, galaxia, planetas, luz que sale del agujero negro)
//   - Nether: el RTX original tal cual
// =====================================================================================
#define AR_DIAG_NUMBERS   0      // v81: numeros de diagnostico con vision nocturna (1 = mostrar; 4.2: apagados, vision nocturna normal)
#define AR_WORLD_WRAP     1024.0 // v82: cada cuanto "da la vuelta" la altura de ToWorld()
#define AR_HYB_SKY        1      // cielo y nubes de Aurora en el mundo normal
#define AR_HYB_GODRAYS    0      // v73: apagados a peticion del usuario (prefiere los rayos de sol del RTX original)
#define AR_HYB_GLARE      1      // destello y reflejos de lente del sol
#define AR_HYB_END        1      // End completo de Aurora
#define AR_HYB_PUDDLES    1    // 2.7: otra vez los de Aurora (desde la 1.0.1 va encima del RTX original, que no tiene charcos)
#define AR_RAIN_WATER_PX  14.0   // 2.7: cuanto mueven la imagen del agua las gotas (pixeles)
#define AR_BOLT_K         40.0    // 3.1: brillo del rayo (veces la luz del cielo)
#define AR_WAVE_GLINT     1.0     // 3.1: brillitos del sol en las olas
#define AR_HAND_LIGHT     1       // 3.5: lo que brilla en tu mano (antorcha, farol, piedra luminosa...) alumbra alrededor
#define AR_HAND_I         18.0    // 4.1: antes 28 (de noche el pasto cercano se veia blanco). 4.0: antes 70 x 0.3 (la noche ya no se oscurece al 30 %)
#define AR_HAND_RANGE     16.0    // 3.5: hasta donde llega (bloques)
#define AR_WAVE_TINT      0.45    // 4.0: antes 1.2 (el agua se ve mas transparente). 3.3: olas de cerca un poco mas claras/oscuras (se multiplica: sirve con cualquier pack)
#define AR_WAVE_RAIN      2.5     // 3.3: gotas de lluvia en el mar y los lagos (fuerza de los circulos)
#define AR_HYB_WET_SAND   0.68    // 3.3: arena, arena roja, esponja mojadas: mas oscuras (no hacen charco)
#define AR_HYB_FOG_KEEP   1.0    // 4.9: rayos de sol y bruma del pack de niebla (Enhanced Fog...) que se conservan sobre el cielo de Aurora
#define AR_HYB_GODRAY_K   1.0    // fuerza de los rayos de sol y el destello (ajustar con capturas)
#define AR_HYB_END_K      1.0    // brillo del End (ajustar con capturas)
#define AR_SKY_PRIOR_K    1.8    // 5 dic: escala del color de cielo del juego (calibrar con los numeros de vision nocturna)
#define AR_SKY_PRIOR_K_NIGHT 18.0  // 1.3: de noche el respaldo salia ~10 veces bajo (al mirar abajo todo se oscurecia; medido en video)
#define AR_SUN_SCALE_LOW  1.36   // 2.6: sol del juego / sol de Aurora de dia (medido); se usa cerca del horizonte
#define AR_STALE_MARK     -12345.0   // 5 dic: marca del seguro contra lo morado (valor que el juego nunca escribe)
#define AR_HYB_SUNQUAD_COS 0.86  // v70: puntos a menos de ~30 grados del sol/luna no sirven para medir el brillo del cielo
#define AR_HYB_WET_DARK   0.80   // v70: suelo mojado (sin charco) un poco mas oscuro
#define AR_HYB_PUDDLE_DARK 0.78  // 3.8: antes 0.50: el suelo se ve a traves del charco (mas transparente)
#define AR_HYB_PORTAL_K   1.0    // v74: brillo del portal del End en el mundo normal
#define AR_PUDDLE_F_MIN   0.15   // reflejo minimo del charco mirando de frente (3.8: antes 0.30, charcos mas transparentes)
#define AR_PUDDLE_CLOUDS  0.35   // 4.2: cuanto se notan las nubes reflejadas en los charcos (0 = nada, 1 = como en el cielo)
#define AR_PUDDLE_F_K     0.80   // 3.8: el reflejo nunca tapa del todo el suelo

// La imagen del juego viene codificada (PQ) cuando hay TAA; aqui se pasa a luz lineal igual que el juego
float3 ArPQDecode(float3 c)
{
    float3 e = pow(max(c, 0.0), 1.0 / 78.84375);
    float3 x = max((e - 0.8359375) / (18.8515625 - 18.6875 * e), 0.0);
    return pow(x, 1.0 / 0.1593017578125) * 10000.0;
}

float3 ArVanillaColor(int2 q)
{
    float3 c = inputThisFrameTAAHistory[q].rgb;
    if (g_view.enableTAA != 0) return ArPQDecode(c);
    float rx = g_view.renderResolution.x;
    if (g_view.renderMethod != 2) rx = floor(rx * 0.5) * 2.0;
    if (rx < g_view.displayResolution.x)
    {
        float4 e = inputIncidentLight[0];
        c = max((c - 0.1) * (e.y / e.x), 0.0);
    }
    return c;
}

float3 ArCameraDir(float2 px)
{
    float2 ndc = (px + 0.5) * g_view.recipDisplayResolution;
    ndc = mad(ndc, float2(2, -2), float2(-1, 1));
    return rayDirFromNDC(ndc);
}

// Pixel de pantalla donde se ve un punto (steve space). false = fuera de pantalla / detras
bool ArProject(float3 pos, out int2 q)
{
    float4 c = mul(float4(pos, 1), g_view.viewProj);
    q = 0;
    if (c.w <= 0.0) return false;
    float2 uv = (c.xy / c.w) * float2(0.5, -0.5) + 0.5;
    if (any(uv < 0.0) || any(uv >= 1.0)) return false;
    q = int2(uv * g_view.displayResolution);
    return true;
}

// Rayo de camara: sabe si en este pixel se ve el cielo y, si no, que se ve.
// v70: el sol y la luna del juego cuentan como cielo (antes se quedaban y se veian como un cuadro grande)
bool ArHybTrace(float3 o, float3 d, float tMax, out float dist, out HitInfo hit)
{
    RayDesc r;
    r.Origin = o;
    r.Direction = d;
    r.TMin = 0.0;
    r.TMax = tMax;
    RayQuery<RAY_FLAG_NONE> q;
    q.TraceRayInline(SceneBVH, RAY_FLAG_SKIP_PROCEDURAL_PRIMITIVES,
        INSTANCE_MASK_OPAQUE_OR_ALPHA_TEST_PRIMARY | INSTANCE_MASK_ALPHA_BLEND_PRIMARY | INSTANCE_MASK_WATER, r);
    int cand = 0;
    while (q.Proceed())
    {
        if (++cand > 24) { q.CommitNonOpaqueTriangleHit(); q.Abort(); continue; }
        HitInfo h = GetCandidateHitInfo(q);
        uint fl = objectInstances[h.objectInstanceIndex].flags;
        if ((fl & (kObjectInstanceFlagClouds | kObjectInstanceFlagSun | kObjectInstanceFlagMoon)) != 0) continue;
        if (h.materialType == MATERIAL_TYPE_ALPHA_BLEND || AlphaTestHitLogic(h))
            q.CommitNonOpaqueTriangleHit();
    }
    dist = tMax;
    hit = (HitInfo)0;
    if (q.CommittedStatus() != COMMITTED_TRIANGLE_HIT) return true;
    hit = GetCommittedHitInfo(q);
    uint cf = objectInstances[hit.objectInstanceIndex].flags;
    if ((cf & (kObjectInstanceFlagClouds | kObjectInstanceFlagSun | kObjectInstanceFlagMoon)) != 0) return true;
    dist = hit.rayT;
    return false;
}

// Brillo del juego comparado con el cielo de Aurora alrededor de un pixel:
// asi el cielo de Aurora queda a la misma "exposicion" que el resto de la imagen del juego.
// v70: 16 puntos en 2 anillos; se ignoran los que caen cerca del sol o la luna (el cuadro del juego los aclara)
// v71: UN SOLO valor para toda la pantalla (rejilla fija de 8x6 puntos, igual para todos los pixeles).
// En la v70 cada pixel media alrededor de si mismo: donde un punto caia en una casa o un arbol, la silueta
// se copiaba en el cielo como "fantasmas" en circulo alrededor del sol.
// v72: el cielo "parpadeaba" porque con pocos puntos el valor saltaba cuando uno entraba o salia del cielo.
// Ahora 256 puntos (16x16), uno por hilo del grupo, con pesos suaves (horizonte y cercania al sol/luna entran
// poco a poco) y promedio en escala logaritmica de los puntos que de verdad parecen cielo (los mas claros).
groupshared float gs_lr[256];
groupshared float gs_w[256];
groupshared float4 gs_sky[256];   // 4.1: color del cielo del juego, altura en la tabla (-1 = no sirve)
groupshared float gs_scale;
groupshared bool gs_live;
groupshared float gs_ratioC;   // 4.0: nubes respecto al cielo (ver ArSkyScaleGroup)
groupshared float gs_sunVis;   // 4.0: el sol se ve desde la camara (un rayo por grupo; antes uno por pixel)
groupshared float gs_wet;      // 2.7: cuanto llueve (0..1): tamano de los charcos
groupshared float gs_skyIrr;   // 2.7: luz del cielo abierto en unidades del juego
float ArSunScale();
float3 ArPriorDir() { return normalize(float3(0.3, 0.35, 0.1)); }

// 3.7: MEMORIA entre cuadros. El alfa de la imagen final no se conserva (el juego la borra), asi que nada se acordaba del
// cuadro anterior. Se usa outputBufferReferencePathTracer (u23): el juego solo lo usa en su modo de depuracion. 5 pixeles
// arriba a la izquierda; se comprueba con un numero fijo y el numero de cuadro (si el juego lo borra o lo usa, no se cree).
// 3.8: comprobado en el juego (fila 17 = 11)
#define AR_MEM_MAGIC 4242.5
#define AR_MEM_N 17   // 15 y 16: color del cielo bajo el horizonte
groupshared bool   gs_memOK;
// 0: altura real, magia, cuadro, tiempo | 1: inicio de la lluvia (s, -1 = no llueve), aurora 0..1, textura de los bloques + 1, magia
// 2: luz de mano rgb + fuerza | 3: posicion de la mano (desde la camara), ultima vez que se reconocio | 4: panel (filas 12 y 18), 2a textura de bloques + 1, textura encendida
// 5: ultima regla que reconocio el objeto, panel (fila 3) | 6: brillo del cielo (log), ultima vez que se vio, 1 = vale
// 7..13: color del cielo del juego a 7 alturas (rgb, tiempo; negro = aun no se ha visto) | 14: colores de la mano vistos (4.7)
groupshared float4 gs_mem[AR_MEM_N];
float ArMemFrame() { return float(g_view.frameCount & 0xFFFFF); }
bool ArMemDims() { uint w, h; outputBufferReferencePathTracer.GetDimensions(w, h); return w >= AR_MEM_N && h >= 1; }
void ArMemRead(uint gi)
{
    if (gi == 0)
    {
        bool ok = ArMemDims();
        [unroll] for (int k = 0; k < AR_MEM_N; k++) gs_mem[k] = ok ? outputBufferReferencePathTracer[int2(k, 0)] : float4(0, 0, 0, 0);
        float df = ArMemFrame() - gs_mem[0].z;
        if (df < 0.0) df += 1048576.0;
        ok = ok && gs_mem[0].y == AR_MEM_MAGIC && df <= 3.0 && gs_mem[1].w == AR_MEM_MAGIC;
        [unroll] for (int k2 = 0; k2 < AR_MEM_N; k2++) ok = ok && ArFinite3(gs_mem[k2].xyz) && !isnan(gs_mem[k2].w) && !isinf(gs_mem[k2].w);
        if (!ok) { [unroll] for (int k3 = 0; k3 < AR_MEM_N; k3++) gs_mem[k3] = float4(0, 0, 0, 0); }   // 4.0: nunca se vuelve a guardar basura
        gs_memOK = ok;
    }
    GroupMemoryBarrierWithGroupSync();
}

// 3.8: lluvia y aurora a partir de la memoria (todos los hilos calculan lo mismo; lo guarda el grupo (0,0))
static float g_arRainStart = -1.0;
void ArMemWeather()
{
    float now = g_view.time;
    float4 m0 = gs_memOK ? gs_mem[0] : float4(0, 0, 0, now);
    float4 m1 = gs_memOK ? gs_mem[1] : float4(-1.0, -1.0, 0, 0);
    float dt = clamp(now - m0.w, 0.0, 0.25);
    // lluvia: se anota cuando empieza; los rayos propios cuentan desde ahi
    bool raining = HasSun() && ArRainLevel() > 0.3;
    float rs = m1.x;
    if (!raining) rs = -1.0;
    else if (rs < 0.0 || rs > now) rs = now;
    g_arRainStart = rs;
    g_arRainT = raining ? (gs_memOK ? now - rs : now) : -1.0;   // sin memoria: un horario fijo (como antes)
    g_arRainSeed = raining ? frac(rs * 0.1373) * 97.0 : 0.0;
    g_arStorm = raining ? 1.0 : 0.0;
    // aurora: sube en ~8 s y se va en ~6 s (antes aparecia y desaparecia de golpe)
    float tgt = ArAuroraTarget();
    float ak = m1.y;
    if (!gs_memOK || ak < 0.0) ak = tgt;
    else ak = tgt > ak ? min(ak + dt / 8.0, tgt) : max(ak - dt / 6.0, tgt);
    g_arAuroraK = saturate(ak);
}

#if AR_HAND_LIGHT
// 4.2: LUZ DE LO QUE TIENES EN LA MANO. Cada objeto se reconoce por los colores EXACTOS de su parte que brilla (los pixeles
// de su textura, sin sombras ni distancia): basta ver 2 o 3 de sus colores. Comprobado con las 2046 texturas de objetos y
// bloques del juego: ninguna otra cosa que puedas llevar en la mano coincide. El grupo (0,0) lo busca con rejillas de 256 rayos:
// 1) primera persona: abajo a la derecha y TAMBIEN fuera de la pantalla (el farol quieto solo ensena el gancho oscuro),
// 2) tercera persona: al centro, a traves del cuerpo (el brazo y la capa tapan el objeto), 3) y 4) solo ese objeto, de cerca.
// shortcut: los colores son los del juego (o de packs con la textura original); con un pack que los repinte solo quedan las
// reglas generales de abajo
#define AR_HAND_ENTRIES 18
#define AR_HAND_KEYS    85
#define AR_HAND_W       ((AR_HAND_KEYS + 19) / 20)   // grupos de 20 colores (se guardan como numeros enteros en la memoria)
#define AR_HAND_WIN     0.6   // 4.7: los colores vistos se juntan durante este tiempo (la llama casi no se ve en un solo cuadro)
#define AR_HAND_HOLD    1.0   // 4.7: segundos que sigue encendido sin reconocerlo, si el mismo objeto sigue en la mano
static const float4 kArHandLight[AR_HAND_ENTRIES] = {   // color de la luz, fuerza
    float4(1.0, 0.22, 0.10, 0.45),   // antorcha redstone
    float4(1.0, 0.72, 0.42, 1.0),   // antorcha
    float4(1.0, 0.72, 0.42, 1.0),   // farol
    float4(1.0, 0.62, 0.30, 1.0),   // fogata
    float4(0.35, 0.85, 1.0, 0.7),   // almas antorcha
    float4(0.35, 0.85, 1.0, 0.7),   // almas farol
    float4(0.35, 0.85, 1.0, 0.7),   // almas fogata
    float4(0.40, 1.0, 0.45, 1.0),   // cobre
    float4(1.0, 0.96, 0.90, 1.0),   // vara end
    float4(0.35, 0.85, 1.0, 0.7),   // encantamientos
    float4(1.0, 0.60, 0.22, 1.0),   // calabaza
    float4(1.0, 0.72, 0.42, 1.0),   // piedra luminosa
    float4(1.0, 0.55, 0.25, 1.0),   // hongo
    float4(1.0, 0.78, 0.30, 1.0),   // rana ocre
    float4(0.45, 1.0, 0.42, 1.0),   // rana verde
    float4(0.95, 0.55, 1.0, 1.0),   // rana perla
    float4(1.0, 0.72, 0.42, 0.5),   // vela
    float4(0.80, 1.0, 0.95, 1.0)    // linterna de mar (textura animada: colores de sus 5 cuadros)
};
static const uint kArHandMin[AR_HAND_ENTRIES] = { 2, 2, 2, 2, 2, 2, 2, 2, 3, 3, 2, 3, 3, 3, 3, 3, 2, 3 };   // cuantos colores distintos hay que ver
static const uint kArHandKey[AR_HAND_KEYS] = {   // objeto << 24 | color rgb
    0x00FD0000, 0x00AF0000,
    0x01FFFF97, 0x01FFD800, 0x01FF8F00,
    0x02F9C966, 0x02F09149, 0x02FFFFD5, 0x02FDFD8B, 0x02C36322,
    0x03B13F00, 0x03C96C03, 0x03DFA21B, 0x03EFCD56, 0x03F9EBAB,
    0x046BEFF3, 0x04B4F6F8, 0x042BDFE5, 0x0401A7AC, 0x0432E8EE, 0x047BFAFE,
    0x0574F1F5, 0x052AC9CF, 0x0503969A, 0x05CFFDFF,
    0x0613A7AB, 0x0625C6CD, 0x065BE3E8, 0x067CF2F5, 0x06D4FEFF, 0x06088F92,
    0x0799EB99, 0x07B7FFB7, 0x0769B26E, 0x0746824D, 0x07DCF8DC,
    0x08F6E2CD, 0x08FFF6E6, 0x08F6EACD, 0x08FFEECD, 0x088A837D, 0x08736565,
    0x09A22929, 0x0958162C, 0x096B002F, 0x094AEDD1, 0x09A2F6E7, 0x09C3FBF1,
    0x0AFFE156, 0x0AFEFFA1, 0x0AFFC264,
    0x0B6F4522, 0x0BCC8654, 0x0BFBDA74, 0x0B886839, 0x0BFFF0DA,
    0x0CFEAC6D, 0x0CE47205, 0x0CFE8738, 0x0CD7510B, 0x0CFFC67F, 0x0CFEDD9F,
    0x0DFAEFB2, 0x0DF7DF92, 0x0DE9CE86, 0x0DD9B86E, 0x0DD7A658,
    0x0ED7EED5, 0x0EBDE1B7, 0x0EA0D39B, 0x0E93C584, 0x0E88B77F,
    0x0FEFE6E1, 0x0FE2D3D3, 0x0FD4BFC8, 0x0FC2A4C3, 0x0FB796BC,
    0x10333065, 0x10212034,
    0x11E1EAE1, 0x11D5E5DF, 0x114A8072, 0x1175ACA0, 0x11508476, 0x1154897E };
// bloques claros que brillan (promedio de la cara): linterna de mar, ranas ocre/verde/perla (lado y tapa)
static const float3 kArBlockM[7] = { float3(0.484, 0.616, 0.558), float3(0.923, 0.836, 0.514), float3(0.964, 0.922, 0.654),
    float3(0.687, 0.842, 0.674), float3(0.806, 0.915, 0.800), float3(0.849, 0.778, 0.795), float3(0.926, 0.884, 0.879) };
groupshared float4 gs_hand;     // rgb = color de la luz (0..1), a = fuerza 0..1
groupshared float3 gs_handPos;
groupshared uint   gs_hi[256];  // objeto + 1 (0 = nada); bits 28-29 = eje de la normal
groupshared float4 gs_hc[256];  // color, brillo del pack
groupshared float  gs_hd[256];  // distancia
groupshared uint   gs_hk[256];  // color clave que se vio + 1 (0 = ninguno)
groupshared float4 gs_hbox;     // caja en pantalla (px) de la rejilla (puede salirse de la pantalla)
groupshared float  gs_hrange;   // 0 = no hay nada
groupshared float  gs_hmean;    // distancia media del objeto
groupshared uint   gs_htarget;  // objeto elegido + 1
groupshared uint   gs_chunkTex; // textura de los bloques del mundo + 1
// T = 0: uno al azar de los objetos (no bloques del mundo) que cruza el rayo; T > 0: solo ese objeto, el punto mas cercano
bool ArHandHit(float3 o, float3 d, float tMax, uint T, uint rnd, out HitInfo hit)
{
    RayDesc r;
    r.Origin = o; r.Direction = d; r.TMin = 0.0; r.TMax = tMax;
    RayQuery<RAY_FLAG_NONE> q;
    q.TraceRayInline(SceneBVH, RAY_FLAG_FORCE_NON_OPAQUE | RAY_FLAG_SKIP_PROCEDURAL_PRIMITIVES,
        INSTANCE_MASK_OPAQUE_OR_ALPHA_TEST_PRIMARY | INSTANCE_MASK_ALPHA_BLEND_PRIMARY, r);
    hit = (HitInfo)0;
    bool ok = false;
    uint k = 0;
    int cand = 0;
    while (q.Proceed())
    {
        if (++cand > 96) { q.Abort(); break; }
        HitInfo h = GetCandidateHitInfo(q);
        if (T != 0)
        {
            if (h.objectInstanceIndex + 1 == T && (!ok || h.rayT < hit.rayT) && AlphaTestHitLogic(h)) { hit = h; ok = true; }
            continue;
        }
        ObjectInstance ob = objectInstances[h.objectInstanceIndex];
        if (ob.flags & kObjectInstanceFlagChunk)
        {
            if (ob.colourTextureIdx != 0xffff) gs_chunkTex = ob.colourTextureIdx + 1;   // todos escriben lo mismo
            continue;
        }
        if ((ob.flags & (kObjectInstanceFlagClouds | kObjectInstanceFlagSun | kObjectInstanceFlagMoon)) != 0 || h.objectInstanceIndex >= 0x0FFFFFFF) continue;
        k++;
        rnd = PcgHashEarly(rnd + k);
        if (rnd % k == 0) { hit = h; ok = true; }
    }
    return ok;
}
float2 ArHandGridPx(uint i, float4 box, float2 jit) { return box.xy + (float2(i % 16, i / 16) + jit) / 16.0 * (box.zw - box.xy); }
void ArHandRay(uint gi, float4 box, float range, uint T, bool behind, float2 jit)
{
    float3 dq = ArCameraDir(ArHandGridPx(gi, box, jit) - 0.5);
    float3 o = g_view.viewOriginSteveSpace;
    if (behind) { o += dq * (gs_hmean + 1.5); dq = -dq; range = 3.0; }   // la cara de atras (la cara de la calabaza)
    HitInfo hh;
    uint id = 0, key = 0; float4 hc = 0; float hd = 0;
    if (range > 0.0 && ArHandHit(o, dq, range, T, PcgHashEarly(gi * 747796405u + g_view.frameCount * 277803737u), hh))
    {
        id = hh.objectInstanceIndex + 1;
        hd = hh.rayT;
        if (T != 0)
        {
            ObjectInstance ho = objectInstances[hh.objectInstanceIndex];
            GeometryInfo hg = GetGeometryInfo(hh, ho);
            SurfaceInfo hs = MaterialVanilla(hh, hg, ho);
            float3 an = abs(hs.normal);
            id |= ((an.x > an.y && an.x > an.z) ? 0u : (an.y > an.z ? 1u : 2u)) << 28;
            hc = float4(saturate(hs.color), saturate(hs.emissive));
            if (ho.colourTextureIdx != 0xffff)
            {   // el pixel tal cual de la textura
                int3 c = int3(round(textures[ho.colourTextureIdx].SampleLevel(pointSampler, hg.uv0, 0).rgb * 255.0));
                // 4.8: antorchas, faroles y fogatas (1..7) con +-8: en la mano son dibujos planos de la textura de objetos y sus
                // colores no llegan exactos (con +-2 nunca se reconocian); los demas +-2. Gana el color mas parecido
                int bestE = 99;
                [loop] for (uint k = 0; k < AR_HAND_KEYS; k++)
                {
                    int3 e = abs(c - int3((kArHandKey[k] >> 16) & 255, (kArHandKey[k] >> 8) & 255, kArHandKey[k] & 255));
                    uint en = kArHandKey[k] >> 24;
                    int me = max(e.x, max(e.y, e.z));
                    if (me <= ((en >= 1u && en <= 7u) ? 8 : 2) && me < bestE) { bestE = me; key = k + 1; }
                }
            }
        }
    }
    gs_hi[gi] = id; gs_hc[gi] = hc; gs_hd[gi] = hd; gs_hk[gi] = key;
}
// caja (px) de los rayos que chocaron con el objeto T en la rejilla "box", agrandada "m" pasos; mean = distancia media
float4 ArHandBoxOf(uint T, float4 box, float m, out float n, out float mean)
{
    float2 lo = 1e9, hi = -1e9; n = 0; mean = 0;
    for (uint i = 0; i < 256; i++)
    {
        if ((gs_hi[i] & 0x0FFFFFFF) != T) continue;
        float2 q = ArHandGridPx(i, box, 0.5);
        lo = min(lo, q); hi = max(hi, q); n += 1.0; mean += gs_hd[i];
    }
    mean /= max(n, 1.0);
    float2 st = (box.zw - box.xy) / 16.0 * m;
    return float4(lo - st, hi + st);
}
// elige el objeto a mirar en la rejilla gruesa: el que ya estaba encendido; si no hay, se turnan todos (uno por cuadro)
uint ArHandPick(float litTex, out float dmin)
{
    uint ids[8] = { 0, 0, 0, 0, 0, 0, 0, 0 }; float dm[8] = { 1e9, 1e9, 1e9, 1e9, 1e9, 1e9, 1e9, 1e9 };
    dmin = 1e9;
    for (uint i = 0; i < 256; i++)
    {
        uint id = gs_hi[i] & 0x0FFFFFFF;
        if (id == 0) continue;
        int s = -1;
        [unroll] for (int k = 0; k < 8; k++) if (s < 0 && (ids[k] == id || ids[k] == 0)) s = k;
        if (s >= 0) { ids[s] = id; dm[s] = min(dm[s], gs_hd[i]); }
        dmin = min(dmin, gs_hd[i]);
    }
    // lo que esta mucho mas lejos que lo mas cercano no cuenta (algo tirado en el suelo, otro jugador)
    uint n = 0, T = 0;
    [unroll] for (int k1 = 0; k1 < 8; k1++) { if (dm[k1] > dmin + 1.2) ids[k1] = 0; if (ids[k1] != 0) n++; }
    if (n == 0) return 0;
    float best = 1e9;
    uint turn = g_view.frameCount % n;
    [unroll] for (int k3 = 0; k3 < 8; k3++) if (ids[k3] != 0) { if (turn == 0 && T == 0) T = ids[k3]; else if (turn > 0) turn--; }
    [unroll] for (int k2 = 0; k2 < 8; k2++)
        if (ids[k2] != 0 && litTex > 0.0 && (float)(objectInstances[ids[k2] - 1].colourTextureIdx + 1) == litTex && dm[k2] < best) { best = dm[k2]; T = ids[k2]; }
    return T;
}
void ArHandScan(uint gi)
{
    float2 res = g_view.displayResolution;
    float now = g_view.time;
    float4 m2 = gs_memOK ? gs_mem[2] : float4(0, 0, 0, 0);        // luz
    float4 m3 = gs_memOK ? gs_mem[3] : float4(0, 0, 0, -100.0);   // posicion, ultima vez que se reconocio
    float age = now >= m3.w ? now - m3.w : 100.0;
    float litTex = gs_memOK && age < AR_HAND_HOLD ? gs_mem[4].w : 0.0;
    if (gi == 0) { gs_chunkTex = 0; gs_htarget = 0; gs_hrange = 0; gs_hmean = 0; gs_hbox = 0; }
    GroupMemoryBarrierWithGroupSync();
    // 1) primera persona: abajo a la derecha, hasta medio alto de pantalla mas alla del borde
    float4 box = float4(0.50, 0.40, 1.30, 1.55) * res.xyxy;
    ArHandRay(gi, box, 3.0, 0, false, 0.5);
    GroupMemoryBarrierWithGroupSync();
    if (gi == 0)
    {
        float dmin; uint T = ArHandPick(litTex, dmin);
        if (T != 0)
        {
            float n, mean;
            gs_hbox = ArHandBoxOf(T, box, 1.5, n, mean);
            gs_htarget = T; gs_hrange = dmin < 2.0 ? 3.0 : -3.0;   // negativo = algo lejos: solo si no hay jugador al centro
        }
    }
    GroupMemoryBarrierWithGroupSync();
    // 2) tercera persona: el jugador esta al centro, a unos 4 bloques
    bool tp = gs_hrange <= 0.0;
    GroupMemoryBarrierWithGroupSync();
    box = float4(0.36, 0.30, 0.64, 0.92) * res.xyxy;
    if (tp) ArHandRay(gi, box, 5.5, 0, false, 0.5);
    GroupMemoryBarrierWithGroupSync();
    if (gi == 0 && tp)
    {
        float dmin; uint T = ArHandPick(litTex, dmin);
        if (T != 0)
        {
            float n, mean;
            gs_hbox = ArHandBoxOf(T, box, 2.5, n, mean);
            gs_htarget = T; gs_hrange = 5.5;
        }
        else gs_hrange = abs(gs_hrange);
    }
    GroupMemoryBarrierWithGroupSync();
    // 3) solo ese objeto: donde esta y de que tamano (siempre de frente: la luz no brinca)
    box = gs_hbox;
    float rng = gs_hrange;
    uint tgt = gs_htarget;
    if (tgt != 0) ArHandRay(gi, box, rng, tgt, false, 0.5); else gs_hi[gi] = 0;
    GroupMemoryBarrierWithGroupSync();
    if (gi == 0 && tgt != 0)
    {
        float n, mean;
        float4 nb = ArHandBoxOf(tgt, box, 1.0, n, mean);
        float3 pos = 0;
        for (uint i = 0; i < 256; i++)
            if ((gs_hi[i] & 0x0FFFFFFF) == tgt) pos += ArCameraDir(ArHandGridPx(i, box, 0.5) - 0.5) * gs_hd[i];
        if (n > 0.0) { gs_hbox = nb; gs_hmean = mean; gs_handPos = pos / n; }
        else gs_htarget = 0;
    }
    GroupMemoryBarrierWithGroupSync();
    box = gs_hbox;
    tgt = gs_htarget;
    GroupMemoryBarrierWithGroupSync();
    // 4) sus colores, de muy cerca; un cuadro de frente y otro por atras, con los rayos un poco movidos cada vez
    uint jr = PcgHashEarly(g_view.frameCount * 1664525u + 7u);
    if (tgt != 0) ArHandRay(gi, box, rng, tgt, (g_view.frameCount & 1) != 0, float2(jr & 255, (jr >> 8) & 255) / 255.0);
    else { gs_hi[gi] = 0; gs_hc[gi] = 0; gs_hk[gi] = 0; }
    GroupMemoryBarrierWithGroupSync();
    if (gi == 0)
    {
        float n = 0, nc = 0, nw = 0, ng = 0, nd = 0, nb = 0, nt1 = 0, nt2 = 0, ngr = 0, emax = 0, esum = 0, mx = 0;
        float3 alb = 0;
        // 4.7: se suman los colores de los ultimos AR_HAND_WIN s (memoria 14 y 5.z; 5.y = cuando empezo)
        float wst = gs_memOK ? gs_mem[5].y : -100.0;
        bool fresh = now < wst || now - wst > AR_HAND_WIN;
        if (fresh) wst = now;
        float accF[5] = { gs_mem[14].x, gs_mem[14].y, gs_mem[14].z, gs_mem[14].w, gs_mem[5].z };
        uint seen[AR_HAND_W];
        [unroll] for (uint s0 = 0; s0 < AR_HAND_W; s0++) seen[s0] = (gs_memOK && !fresh) ? ((uint)accF[s0] & 0xFFFFFu) : 0u;
        if (tgt != 0)
        {
            for (uint i = 0; i < 256; i++)
            {
                uint h = gs_hi[i];
                if ((h & 0x0FFFFFFF) != tgt) continue;
                if (gs_hk[i] != 0) seen[(gs_hk[i] - 1) / 20] |= 1u << ((gs_hk[i] - 1) % 20);
                float3 c = ToLinear(gs_hc[i].rgb);
                float L = Luma(c);
                n += 1.0; alb += c; mx = max(mx, L);
                if (L > 0.85 && c.r > 0.9 && c.g > 0.75) nc += 1.0;                                 // casi blanco amarillento
                else if (c.r > 0.9 && c.g > 0.5 && c.b < 0.6 * c.r && L > 0.55) nw += 1.0;          // brillo calido
                if (c.g > c.r * 1.15 && c.g > c.b && L > 0.03) ng += 1.0;                           // verde
                if (L < 0.12) nd += 1.0;                                                            // oscuro
                if (c.r > 1.5 * c.b && L < 0.3 && c.r > 0.03) nb += 1.0;                            // cafe / madera
                if (c.r > 0.95 && c.g > 0.55 && c.g < 0.8 && c.b < 0.02) nt1 += 1.0;                // llama: amarillo puro
                if (c.r > 0.95 && c.g > 0.95 && c.b > 0.2) nt2 += 1.0;                              // llama: amarillo palido o blanco
                if (Max3(c) - min(min(c.r, c.g), c.b) < 0.15 * Max3(c)) ngr += 1.0;                 // gris (piedra de una mena)
                emax = max(emax, gs_hc[i].a);
                esum += gs_hc[i].a;
            }
        }
        // 3.9: texturas de los bloques del mundo: se recuerdan las 2 ultimas distintas (puede haber mas de una hoja de texturas)
        float texA = gs_memOK ? gs_mem[1].z : 0.0, texB = gs_memOK ? gs_mem[4].z : 0.0;
        if (gs_chunkTex != 0 && (float)gs_chunkTex != texA) { texB = texA; texA = (float)gs_chunkTex; }
        float4 L4 = 0;
        float atlas = 0.0, rule = 0.0;
        uint tt1 = tgt != 0 ? objectInstances[tgt - 1].colourTextureIdx + 1 : 0u;
        // por sus colores exactos (el primero de la tabla que cumpla: la antorcha de redstone va antes que la normal)
        uint cnt[AR_HAND_ENTRIES];
        [unroll] for (uint e0 = 0; e0 < AR_HAND_ENTRIES; e0++) cnt[e0] = 0;
        [loop] for (uint k = 0; k < AR_HAND_KEYS; k++) if (seen[k / 20] & (1u << (k % 20))) cnt[kArHandKey[k] >> 24]++;
        [loop] for (uint e = 0; e < AR_HAND_ENTRIES; e++) if (rule == 0.0 && tgt != 0 && cnt[e] >= kArHandMin[e]) { rule = 10.0 + e; L4 = kArHandLight[e]; }
        // si hace un instante se reconocio por sus colores, se espera (por atras la calabaza no ensena la cara): el color no cambia
        bool wait = gs_memOK && age < 0.35 && gs_mem[5].x >= 10.0 && (float)tt1 == gs_mem[4].w;
        if (rule == 0.0 && n >= 6.0 && !wait)
        {   // reglas generales (packs con otras texturas, linterna de mar, magma...)
            float3 mAlb = alb / n;
            atlas = (texA == 0.0 && texB == 0.0) ? 0.0 : (((float)tt1 == texA || (float)tt1 == texB) ? 1.0 : 2.0);   // 0 = no se sabe, 1 = bloques, 2 = otra
            float dm = 1.0; int bm = 0;
            [unroll] for (int b = 0; b < 7; b++)
            {   // en las ranas se ven lado y tapa a la vez: tambien cuenta la mezcla de los dos
                float3 mm = (b & 1) ? lerp(kArBlockM[b], kArBlockM[b + 1], 0.5) : kArBlockM[b];
                float er = min(Max3(abs(mAlb - kArBlockM[b])), Max3(abs(mAlb - mm))); if (er < dm) { dm = er; bm = b; }
            }
            const float3 warm = float3(1.0, 0.72, 0.42);
            // 1 antorcha (colores de llama), 3 calabaza / piedra luminosa / hongo, 4 lampara de redstone, 5 linterna de mar y ranas,
            // 6 brillo que da el pack (solo bloques)
            if (nt1 > 0.0 && nt2 > 0.0 && (atlas != 2.0 || nt1 + nt2 >= 0.25 * n)) { rule = 1.0; L4 = float4(warm, 1.0); }   // 4.8: como la 4.1 (objeto plano: la llama es 1/4 de lo visible)
            // 4.6: 3 y 4 solo con la textura de bloques y brillo del pack (el oro, el catalejo y las pepitas pasaban por sus colores)
            else if (atlas == 1.0 && esum >= 0.05 * n && nw >= 0.03 * n && nc >= 1.0 && nd >= 1.0 && ng < 0.1 * n && ngr < 0.15 * n) { rule = 3.0; L4 = float4(warm, 1.0); }
            else if (atlas == 1.0 && esum >= 0.05 * n && nw >= 0.05 * n && nd >= 0.25 * n && nb >= 0.4 * n && mx < 0.8 && ng < 0.05 * n) { rule = 4.0; L4 = float4(warm, 1.0); }
            else if (atlas == 1.0 && esum >= 0.05 * n && dm < 0.03) { rule = 5.0;   // 4.6: con brillo del pack (bloques amarillos parecidos a la rana ocre)
                float3 bc = kArBlockM[bm]; L4 = float4(lerp(bc / Max3(bc), 1.0, 0.2), 1.0); }
            else if (atlas == 1.0 && esum >= 0.08 * n) { rule = 6.0;   // 4.6: promedio (las menas tienen puntitos de 0.165 y pasaban)
            L4 = float4(lerp(mAlb / max(Max3(mAlb), 0.05), warm, 0.4), 1.0); }
        }
        if (rule > 0.0)
        {
            m2 = float4(m2.a > 0.05 ? lerp(m2.rgb, L4.rgb, 0.3) : L4.rgb, L4.a);
            m3 = float4(gs_handPos, now);
            litTex = (float)tt1;
        }
        else
        {
            litTex = gs_memOK ? gs_mem[4].w : 0.0;
            bool same = tgt != 0 && (float)tt1 == litTex;   // 4.7: el objeto encendido sigue en la mano: aguanta AR_HAND_HOLD s
            if (same && age < AR_HAND_HOLD) m3.xyz = gs_handPos;   // sigue al objeto aunque este cuadro no se vea su brillo
            if (age > (same ? AR_HAND_HOLD : 0.35)) m2.a = max(m2.a - clamp(now - gs_mem[0].w, 0.0, 0.25) / 0.25, 0.0);   // otro objeto o nada: se apaga
        }
        gs_hand = m2;
        gs_handPos = g_view.viewOriginSteveSpace + m3.xyz;
        gs_mem[2] = m2; gs_mem[3] = m3;
        gs_mem[1].z = texA;
        // panel: fila 12 = textura x100000 (1 = bloques) + regla x1000 (10 o mas = objeto de la tabla; 0 = no lo reconocio);
        // fila 18 = fuerza x1000000 + tercera persona x1000 + rayos; fila 3 = brillo del pack x99
        gs_mem[4] = float4(rule * 1000.0 + atlas * 100000.0, round(saturate(m2.a) * 9.0) * 1000000.0 + (tp ? 1000.0 : 0.0) + n, texB, litTex);
        gs_mem[5] = float4(rule > 0.0 ? rule : (gs_memOK ? gs_mem[5].x : 0.0), wst, (float)seen[4], round(saturate(emax) * 99.0));
        gs_mem[14] = float4((float)seen[0], (float)seen[1], (float)seen[2], (float)seen[3]);
    }
    GroupMemoryBarrierWithGroupSync();
}
void ArHandLightGroup(uint gi, bool writer)
{
    if (writer) ArHandScan(gi);                         // el grupo (0,0) mira el objeto
    else
    {   // los demas leen lo que dejo el grupo (0,0) (sin memoria no hay luz de mano)
        if (gi == 0)
        {
            gs_hand = gs_memOK ? gs_mem[2] : float4(0, 0, 0, 0);
            gs_handPos = g_view.viewOriginSteveSpace + (gs_memOK ? gs_mem[3].xyz : float3(0, 0, 0));
        }
        GroupMemoryBarrierWithGroupSync();
    }
}
#endif

// 4.0: EL CIELO ES EL DEL JUEGO. Aqui solo se mide su brillo comparado con el de Aurora (gs_scale), para que nubes, charcos,
// auroras y rayos queden a la misma luz. Lo mide el grupo (0,0) con 256 puntos y lo guarda en la memoria u23; los demas lo
// leen. Cambia poco a poco (~3 s) y si no hay cielo a la vista se queda igual. Antes cada grupo de 16x16 lanzaba sus 256
// rayos (un rayo extra por pixel) y el valor dependia de la luz del sol/luna: saltaba al amanecer y al anochecer.
// 4.1: cuanto tapa el sol / la luna cuadrados del juego (1 = del todo). Sus cuadros llegan a ~17 grados con todo y halo
float ArSunQuadW(float3 d)  { return smoothstep(0.899, 0.951, dot(d, getTrueDirectionToSun())); }    // 26 a 18 grados
float ArMoonQuadW(float3 d) { return smoothstep(0.961, 0.985, dot(d, getTrueDirectionToMoon())); }   // 16 a 10 grados
float ArSkyBin(float y) { return sqrt(saturate(y / 0.8)) * 6.0; }   // 7 alturas, mas juntas cerca del horizonte
// Desde muy arriba se ve cielo bajo el horizonte, mucho mas oscuro: 2 alturas mas (7: y = -0.12, 8: y = -0.5)
float ArSkyBinLow(float y) { return 7.0 + saturate((-y - 0.12) / 0.38); }
int ArSkyMem(int b) { return b < 7 ? 7 + b : 8 + b; }   // la 14 es de la mano
// Color del cielo del juego a esa altura, sin el sol ni la luna (lo mide ArSkyScaleGroup)
float3 ArGameSky(float y, float3 fallback)
{
    if (y < 0.0)
    {
        float3 h = gs_mem[7].rgb, l0 = gs_mem[15].rgb, l1 = gs_mem[16].rgb;
        if (Luma(l0) <= 0.0) l0 = l1;
        if (Luma(l1) <= 0.0) l1 = l0;
        if (Luma(h) <= 0.0 || Luma(l0) <= 0.0) return fallback;
        return y > -0.12 ? lerp(h, l0, -y / 0.12) : lerp(l0, l1, ArSkyBinLow(y) - 7.0);
    }
    float t = ArSkyBin(y);
    uint a = min(uint(t), 5u);
    float3 c0 = gs_mem[7 + a].rgb, c1 = gs_mem[8 + a].rgb;
    return (Luma(c0) > 0.0 && Luma(c1) > 0.0) ? lerp(c0, c1, t - float(a)) : fallback;
}
// Sol y luna redondos de Aurora sobre el cielo del juego; el sol crece un poco junto al horizonte, como en la vida real
float3 ArSunMoon(float3 d)
{
    float3 s = getTrueDirectionToSun(), m = getTrueDirectionToMoon();
    float sd = saturate(dot(d, s)), md = saturate(dot(d, m));
    float up = smoothstep(0.0, 0.45, s.y), k = lerp(2.2, 1.0, up);
    float disc = 1.0 - smoothstep(0.00020 * k * k, 0.00030 * k * k, 2.0 * (1.0 - sd));
    float3 sc = lerp(float3(1.0, 0.62, 0.28), float3(1.0, 0.92, 0.80), up);
    float3 c = sc * (disc * lerp(16.0, 60.0, up) + pow(sd, 300.0) * 0.6 + pow(sd, 48.0) * 0.15) * saturate(s.y * 8.0 + 0.7) * ArSunQuadW(d);
    float r2 = 2.0 * (1.0 - md);
    float mdisc = 1.0 - smoothstep(0.00085, 0.00105, r2);
    float3 mt = normalize(cross(m, float3(0.31, 0.95, 0.07)));
    float maria = Fbm(float2(dot(d, mt), dot(d, cross(m, mt))) * 420.0 + 3.1);
    c += (float3(0.80, 0.84, 0.95) * lerp(1.1, 0.55, smoothstep(0.42, 0.68, maria)) * (1.0 - 0.35 * saturate(r2 / 0.00105)) * 0.17 * mdisc
          + float3(0.10, 0.14, 0.25) * (pow(md, 400.0) * 0.06 + pow(md, 90.0) * 0.02)) * ArMoonQuadW(d);
    return c * ((1.0 - ArRainLevel()) * smoothstep(-0.10, -0.02, d.y));   // bajo el horizonte no se ven (volando muy alto)
}

void ArSkyScaleGroup(uint gi, bool writer)
{
    float prior = log(AR_SUN_SCALE_LOW) + lerp(log(AR_SKY_PRIOR_K_NIGHT), log(AR_SKY_PRIOR_K), DayFactor());
    if (writer)
    {
        int2 res = int2(g_view.displayResolution);
        float2 jt = frac(float(g_view.frameCount & 1023) * float2(0.7549, 0.5698) + 0.5);   // 4.1: cada cuadro mira otros puntos (todas las alturas)
        int2 q = clamp(int2((float2(gi & 15, gi >> 4) + jt) / 16.0 * float2(res)), int2(0, 0), res - 1);
        float3 dq = ArCameraDir(float2(q));
        bool low = dq.y > -0.02 || dq.y < -0.12;
        gs_sky[gi] = float4(0, 0, 0, -1.0);
        float w = smoothstep(0.05, 0.20, dq.y);
        w *= 1.0 - smoothstep(AR_HYB_SUNQUAD_COS - 0.06, AR_HYB_SUNQUAD_COS, max(dot(dq, getTrueDirectionToSun()), dot(dq, getTrueDirectionToMoon())));
        float v = 0.0;
        if (low)
        {
            float sdist; HitInfo sh;
            if (!ArHybTrace(g_view.viewOriginSteveSpace, dq, 10000.0, sdist, sh)) w = 0.0;
            else
            {
                float3 vc = ArVanillaColor(q);
                if (ArFinite3(vc) && Luma(vc) > 1e-6 && ArSunQuadW(dq) + ArMoonQuadW(dq) <= 0.0) gs_sky[gi] = float4(vc, dq.y < -0.12 ? ArSkyBinLow(dq.y) : ArSkyBin(dq.y));
                v = Luma(vc) / max(Luma(SkyBase(dq)), 1e-5);
                if (!(v > 1e-6) || isinf(v)) w = 0.0;
            }
        }
        gs_lr[gi] = w > 0.0 ? log(v) : 0.0;
        gs_w[gi] = w;
        GroupMemoryBarrierWithGroupSync();
    }
    if (gi == 0)
    {
        float4 m = gs_memOK ? gs_mem[6] : float4(0, 0, 0, 0);   // x = log del brillo, y = ultima vez que se vio cielo, z = 1 si vale
        float now = g_view.time;
        float lk = m.z == 1.0 ? m.x : prior;
        if (writer)
        {
            float sw = 0, sl = 0;
            for (int i = 0; i < 256; i++) { sw += gs_w[i]; sl += gs_w[i] * gs_lr[i]; }
            if (sw > 3.0)
            {
                float lm = clamp(sl / sw, prior - 2.0, prior + 1.2);   // tope: una medida rara no apaga ni quema las nubes
                float dt = clamp(now - gs_mem[0].w, 0.0, 0.25);
                float seen = now - m.y;
                bool snap = m.z != 1.0 || seen > 1.0 || seen < 0.0;    // el cielo reaparece (salir de una cueva): sin deslizarse
                float tau = abs(lm - lk) > 1.5 ? 0.6 : 3.0;            // /time set: mas rapido
                gs_mem[6] = float4(snap ? lm : lerp(lk, lm, 1.0 - exp(-dt / tau)), now, 1.0, 0.0);
            }
            else gs_mem[6] = float4(lk, m.y, m.z, 0.0);
            // 4.1: color del cielo del juego por altura; cuentan mas los puntos cercanos al sol / la luna (el atardecer no es parejo)
            [loop] for (int b = 0; b < 9; b++)
            {
                float4 mb = gs_memOK ? gs_mem[ArSkyMem(b)] : float4(0, 0, 0, 0), a = 0.0;
                [loop] for (int j = 0; j < 256; j++)
                {
                    if (gs_sky[j].w < 0.0) continue;
                    float3 dj = ArCameraDir((float2(j & 15, j >> 4) + 0.5) / 16.0 * g_view.displayResolution);
                    float nr = max(dot(dj, getTrueDirectionToSun()), dot(dj, getTrueDirectionToMoon()));
                    a += float4(gs_sky[j].rgb, 1.0) * (saturate(1.0 - abs(gs_sky[j].w - b)) * (0.02 + pow(saturate(nr), 6.0)));
                }
                if (a.w > 0.005)
                {
                    bool fresh = Luma(mb.rgb) > 0.0 && abs(now - mb.w) < 1.0;
                    float dts = clamp(now - gs_mem[0].w, 0.0, 0.25);
                    mb = float4(fresh ? lerp(mb.rgb, a.rgb / a.w, 1.0 - exp(-dts / 0.4)) : a.rgb / a.w, now);
                }
                gs_mem[ArSkyMem(b)] = mb;
            }
            [unroll] for (int b1 = 1; b1 < 7; b1++) if (Luma(gs_mem[7 + b1].rgb) <= 0.0) gs_mem[7 + b1].rgb = gs_mem[6 + b1].rgb;   // altura sin ver: la vecina
            [unroll] for (int b2 = 5; b2 >= 0; b2--) if (Luma(gs_mem[7 + b2].rgb) <= 0.0) gs_mem[7 + b2].rgb = gs_mem[8 + b2].rgb;
        }
        gs_scale = exp(lk);
        // nubes: con la luz propia de Aurora salian 11 veces mas claras que el cielo de noche y ~2 al atardecer (ese salto era
        // el cambio brusco). Tope: 1.6 veces de noche, 3.4 de dia (como estaba)
        float3 L;
        float cl = Luma(PrimaryLightColor(L)) * 0.46 + Luma(SkyAmbientColor(float3(0, 1, 0))) * 0.75;
        float nat = cl / max(Luma(SkyBase(ArPriorDir())), 1e-5);
        gs_ratioC = min(1.0, lerp(1.6, 3.4, DayFactor()) / max(nat, 1e-3));
        gs_wet = ArRainLevel();
        gs_skyIrr = gs_scale * Luma(SkyBase(float3(0, 1, 0)));
        float3 Ls = getTrueDirectionToSun();
        gs_sunVis = (Ls.y > -0.02 && ArRainLevel() < 0.99) ? TraceVisibility(g_view.viewOriginSteveSpace, Ls, 10000.0) : 0.0;
    }
    GroupMemoryBarrierWithGroupSync();
}

// 4.0: distancia (bloques) donde el juego termina de desvanecer el mundo; 400 si los datos no cuadran
float ArRenderEnd()
{
    float2 sb = g_view.distanceFadeScaleBias;
    if (!(sb.x > 0.0) || isinf(sb.x) || isnan(sb.y)) return 400.0;
    float endD = (1.0 - sb.y) / sb.x;
    return (endD > 16.0 && endD < 4000.0) ? endD : 400.0;
}
// 4.0: lo que Aurora pone en el agua se apaga poco a poco hacia la orilla (antes se cortaba y dejaba un aro)
float ArFarFade(float dist) { float e = min(ArRenderEnd(), 1000.0); return 1.0 - smoothstep(e * 0.45, e * 0.92, dist); }

// Fuerza de la luz del sol del juego comparada con la de Aurora (para rayos de sol, destello y End)
float ArSunScale()
{
    float3 L;
    float al = Luma(PrimaryLightColor(L));
    float vl = Luma(max(g_view.sunColour, 0.0));
    float r = (al <= 1e-4 || vl <= 1e-4) ? 1.0 : vl / al;
    if (!HasSun()) return r;   // End: igual que antes
    // 2.6: con el sol (o la luna) cerca del horizonte las dos luces tienden a 0 y su razon se disparaba o saltaba a 1
    // (el cielo se aclaraba de golpe al anochecer/amanecer). Ahi se usa el valor de dia, de forma gradual: asi tambien
    // queda igual en el cuadro en que el juego cambia del sol a la luna.
    float w = smoothstep(0.03, 0.15, L.y);
    // 3.4: con lluvia el juego apaga casi del todo el color de su sol (medido en video: la razon caia a 0.001) y el
    // cielo de Aurora se iba a negro; cuando llegaba a 0 exacto volvia a 1 y el cielo regresaba. De dia con lluvia se
    // usa el valor normal de dia.
    float lr = lerp(log(clamp(r, 1e-3, 1e3)), log(AR_SUN_SCALE_LOW), smoothstep(0.05, 0.3, ArRainLevel()));   // 3.5: tambien de noche (el cielo seguia oscureciendose un rato)
    return exp(lerp(log(AR_SUN_SCALE_LOW), lr, w));
}

// 2.9: mueve lo que se ve en el agua (olas, gotas) copiando la imagen del juego de un pixel cercano, pero SOLO si ese
// pixel tambien es agua: asi no se arrastran orillas, barcos ni bloques dentro del agua (pasaba con algunos packs)
float3 ArWaterShift(float3 col, int2 p, int2 off, float3 o, float k)
{
    if (all(off == 0)) return col;
    int2 q = clamp(p + off, int2(0, 0), int2(g_view.displayResolution) - 1);
    float sd; HitInfo sh;
    if (ArHybTrace(o, ArCameraDir(float2(q)), 10000.0, sd, sh) || sh.materialType != MATERIAL_TYPE_WATER) return col;
    float3 c2 = ArVanillaColor(q);
    return ArFinite3(c2) ? lerp(col, c2, k) : col;
}

static float g_arWaterRain = 0.0;   // 3.3: lluvia que le cae a este pixel de agua
#if AR_HYB_PUDDLES
// v71: la lluvia llega aunque haya pasto alto, flores o helechos encima del bloque (antes dejaban el bloque seco
// y los charcos salian en cuadros). Hojas y plantas a mas de 1.5 bloques si tapan.
float ArHybRainVis(float3 origin)
{
    RayDesc r;
    r.Origin = origin;
    r.Direction = float3(0, 1, 0);
    r.TMin = 0.0;
    r.TMax = 512.0;
    RayQuery<RAY_FLAG_NONE> q;
    q.TraceRayInline(SceneBVH, RAY_FLAG_SKIP_PROCEDURAL_PRIMITIVES | RAY_FLAG_FORCE_NON_OPAQUE,
        INSTANCE_MASK_OPAQUE_OR_ALPHA_TEST_SECONDARY | INSTANCE_MASK_OPAQUE_OR_ALPHA_TEST_CHUNKS | INSTANCE_MASK_ALPHA_BLEND_SECONDARY | INSTANCE_MASK_WATER, r);   // 2.7: con agua encima no llueve
    int cand = 0;
    while (q.Proceed())
    {
        if (++cand > 24) { q.CommitNonOpaqueTriangleHit(); q.Abort(); continue; }
        HitInfo h = GetCandidateHitInfo(q);
        uint fl = objectInstances[h.objectInstanceIndex].flags;
        if ((fl & kObjectInstanceFlagClouds) != 0) continue;
        if ((fl & kObjectInstanceFlagChunk) == 0) continue;
        if (h.materialType == MATERIAL_TYPE_ALPHA_TEST && h.rayT < 1.5) continue;
        if (h.materialType == MATERIAL_TYPE_WATER && h.rayT > 64.0) continue;   // 2.8: solo agua cercana (mar, lago) tapa la lluvia
        q.CommitNonOpaqueTriangleHit();
        q.Abort();
    }
    return q.CommittedStatus() == COMMITTED_TRIANGLE_HIT ? 0.0 : 1.0;
}

// gotas de lluvia: ondas circulares (dos capas); devuelve cuanto se inclina la superficie (x, z)
float2 ArRainRipple(float2 xz)
{
    float tt = g_view.time * 6.0;
    float2 rip = 0;
    [unroll] for (int ly = 0; ly < 2; ly++)
    {
        float sc = ly == 0 ? 1.6 : 2.7;
        float2 gp = xz * sc + ly * 17.3;
        float2 cell = floor(gp);
        float rnd = frac(sin(dot(cell, float2(12.9898, 78.233))) * 43758.5453);
        float2 ctr = 0.3 + 0.4 * float2(rnd, frac(rnd * 7.13));
        float ph = frac(tt * (0.22 + 0.1 * ly) + rnd);
        float2 dv = frac(gp) - ctr;
        float dd = length(dv);
        float rr = dd - ph * 0.42;
        float ring = exp(-rr * rr * 700.0) * (1.0 - ph) * sin(rr * 120.0);
        rip += dv / max(dd, 1e-3) * ring;
    }
    return rip * 0.10;
}

// 2.7: gotas sobre el agua (lagos, mar, rios) mientras llueve y le cae lluvia
float3 ArHybRainOnWater(float3 col, int2 p, float3 o, float3 d, float dist)
{
    float rain = ArRainLevel();
    if (rain <= 0.01 || dist > 200.0 || ArDryBiome() > 0.5) return col;
    float3 pos = o + d * dist;
    if (ArHybRainVis(pos + float3(0, 0.05, 0)) <= 0.0) return col;   // bajo techo o puente: sin gotas
    g_arWaterRain = rain;   // 3.3: las olas tambien llevan los circulos de las gotas (de lejos tambien)
    if (dist > 120.0) return col;
    float2 rip = ArRainRipple(ToWorld(pos).xz) * rain;
    int2 off = int2(rip * AR_RAIN_WATER_PX * saturate(6.0 / max(dist, 1.0)));
    return ArWaterShift(col, p, off, o, 1.0);
}

// Charcos y suelo mojado encima de la imagen del juego (reglas de la Aurora normal v47-v66)
// 2.7: los charcos crecen poco a poco mientras llueve y se secan despacio al parar (gs_wet); el agua no cae
// debajo del agua; bloques que absorben (arena, nieve, esponja...) o calientes/brillantes (magma) no hacen charco
float3 ArHybRain(float3 col, int2 p, float3 o, float3 d, HitInfo hit)
{
    float rain = max(ArRainLevel() * 0.6, gs_wet);   // suelo mojado: rapido; charcos: con gs_wet (abajo)
    if (rain <= 0.01) return col;
    if (ArDryBiome() > 0.5 || ArSnowBiome() > 0.5) return col;   // 3.3: en desierto no llueve; en la nieve nieva
    if (hit.materialType == MATERIAL_TYPE_WATER || hit.materialType == MATERIAL_TYPE_ALPHA_BLEND) return col;
    ObjectInstance obj = objectInstances[hit.objectInstanceIndex];
    if ((obj.flags & kObjectInstanceFlagChunk) == 0) return col;   // solo bloques del mundo

    GeometryInfo gi = GetGeometryInfo(hit, obj);
    float3 gn = normalize(gi.modelSpaceGeometryNormal);
    if (dot(gn, d) > 0) gn = -gn;
    if (gn.y < 0.3) return col;

    float3 pos = o + d * hit.rayT;
    float wet = rain * saturate((gn.y - 0.3) * 2.0) * ArHybRainVis(pos + gn * 0.02);
    if (wet <= 0.0) return col;

    float puddle = 0;
    float soak = 0;   // 3.3: arena y parecidos: se ven mojados (mas oscuros) en vez de hacer charco
    float3 wp = ToWorld(pos);
    if (gn.y > 0.9 && hit.materialType != MATERIAL_TYPE_ALPHA_TEST)   // sin charcos en hojas, flores, rejas
    {
        SurfaceInfo si = MaterialVanilla(hit, gi, obj);
        float3 bc = si.color;
        float lb = Luma(bc);
        float sat = Max3(bc) - min(min(bc.r, bc.g), bc.b);
        float sand = step(0.48, lb) * step(bc.b, bc.g) * step(bc.g, bc.r * 1.03) * step(0.10, bc.r - bc.b);
        float redSand = step(0.30, lb) * step(0.30, bc.r - bc.b) * step(bc.g, bc.r * 0.80);
        // 3.3: nieve y capas de nieve: blanca (un poco azulada), mate; o una capa que no llega al borde del bloque
        float white = step(0.62, lb) * step(sat, 0.12) * step(bc.r * 0.93, bc.b);
        float layerTop = step(0.06, abs(frac(wp.y + 0.5) - 0.5));
        float snow = white * max(step(0.45, si.roughness), layerTop);
        float sponge = step(0.40, lb) * step(0.30, sat) * step(bc.b * 2.0, bc.g) * step(bc.r * 0.75, bc.g) * step(bc.g * 0.85, bc.r);   // 2.7: esponja/paja
        float hot = step(0.10, si.emissive);   // 2.7: magma, lava, piedra luminosa...: el agua se evapora
        soak = saturate(sand + redSand + sponge);
        float absorbs = saturate(soak + snow);   // 2.9: sin la regla de arena de almas (quitaba tierra y caminos)
        if (si.metalness > 0.5) { absorbs = 0; soak = 0; }
        if (snow > 0.0) soak = 0;   // la nieve se queda blanca
        absorbs = max(absorbs, hot);
        if (hot > 0.0) soak = 0;
        float pn = Fbm(wp.xz * 0.11) * 0.85 + Fbm(wp.xz * 0.45) * 0.15;
        // 3.3: con el suelo ya mojado cubren casi todo el suelo; al empezar a llover pocos y chicos
        float th = AR_PUDDLE_THRESHOLD + 0.10 - 0.378 * gs_wet;   // 3.9: ~95 % (umbral 0.282, simulado; 3.4: 0.315 = 90 %)
        puddle = smoothstep(th, th + 0.025, pn) * saturate(gs_wet * 3.0) * (1.0 - absorbs);   // aqui ya se sabe que le cae lluvia (wet > 0)
        if (puddle > 0.0)
        {
            // cerca del fuego, lava o fogatas el agua se evapora
            [loop] for (int pl = 0; pl < min(16, (int)ARLightCount()); pl++)
            {
                LightInfo li = ARGetLight(pl);
                float3 lc = ToLinear(UnpackLight(li.packedData).color);
                float warmL = saturate((lc.r - lc.b) / max(Max3(lc), 0.01));
                puddle *= lerp(1.0, smoothstep(1.5, 3.0, length(li.position - pos)), warmL);
            }
        }
    }

    // suelo mojado: un poco mas oscuro (arena y parecidos bastante mas)
    col *= lerp(1.0, AR_HYB_WET_DARK, wet * (1.0 - puddle));
    col *= lerp(1.0, AR_HYB_WET_SAND, wet * soak);
    if (puddle <= 0.001) return col;

    float2 rip = ArRainRipple(wp.xz) * ArRainLevel();   // gotas: solo mientras llueve
    float3 pn3 = normalize(float3(rip.x, 1.0, rip.y));
    float3 rd = reflect(d, pn3);
    if (rd.y < 0.01) rd = normalize(float3(rd.x, 0.01, rd.z));

    // que se refleja: cielo de Aurora, o lo que el juego ya dibujo en pantalla
    float3 ro = pos + float3(0, 0.02, 0);
    float rt; HitInfo rh;
    float3 refl;
    bool rsky = ArHybTrace(ro, rd, 512.0, rt, rh);
    int2 q;
    if (rsky)
    {
        refl = SkyBase(rd) * gs_scale;   // 4.0: sin apagarlo de noche: gs_scale ya es la luz del cielo que se ve
        // 4.2: nubes muy tenues: un solo punto de la capa de nubes (el recorrido completo en cada charco bajaria los FPS)
        float cl = 1.0 - CloudShadow(wp, normalize(float3(rd.x, max(rd.y, 0.08), rd.z)));
        if (cl > 0.0)
        {
            float3 Lc; float3 lcc = PrimaryLightColor(Lc);
            refl = lerp(refl, (lcc * 0.55 + SkyAmbientColor(float3(0, 1, 0)) * 0.75) * gs_scale * gs_ratioC, cl * AR_PUDDLE_CLOUDS);
        }
    }
    else
    {
        float3 hp = ro + rd * rt;
        float3 toH = hp - o;
        float lh = length(toH);
        if (ArProject(hp, q) && TraceVisibility(o, toH / lh, lh - 0.05) > 0.5)
            refl = ArVanillaColor(q);             // lo reflejado se ve en pantalla: se copia del juego
        else
            refl = col * 0.6;                     // no se ve: aproximado con la luz de este mismo punto
    }
    float cosV = saturate(dot(-d, pn3));
    float F = max(0.02 + 0.98 * pow(1.0 - cosV, 5.0), AR_PUDDLE_F_MIN) * AR_PUDDLE_F_K;
    float3 under = col * AR_HYB_PUDDLE_DARK;
    float3 wetCol = under * (1.0 - F) + refl * F;
    if (any(isnan(wetCol)) || any(isinf(wetCol))) return col;
    return lerp(col, wetCol, puddle);
}
#endif


// v81 DIAGNOSTICO: con vision nocturna muestra numeros arriba a la izquierda (fila 1: altura que usa Aurora para las nubes,
// fila 2: origen del agua del juego (y), fila 3: camara en "steve space" (y), filas 4-5: X y Z que usa Aurora)
static const uint kArFont[11] = { 0x7B6F, 0x2C97, 0x73E7, 0x73CF, 0x5BC9, 0x79CF, 0x79EF, 0x7249, 0x7BEF, 0x7BCF, 0x01C0 };
bool ArDiagNumber(int2 p, int2 org, float v)
{
    const int cs = 6;                       // tamano de cada cuadrito
    int2 q = p - org;
    if (q.y < 0 || q.y >= 5 * cs || q.x < 0 || q.x >= 9 * 4 * cs) return false;
    int ci = q.x / (4 * cs);                // caracter
    int cx = (q.x % (4 * cs)) / cs;         // columna 0..3 (3 = espacio)
    int cy = q.y / cs;
    if (cx >= 3) return false;
    int iv = (int)round(abs(v));
    bool neg = v < -0.5;
    // caracter 0 = signo, 1..8 = digitos
    uint glyph = 0;
    if (ci == 0) { if (!neg) return false; glyph = kArFont[10]; }
    else
    {
        int pos = 8 - ci;                   // potencia de 10
        int pw = 1; for (int k = 0; k < pos; k++) pw *= 10;
        if (iv < pw && pos > 0) return false;   // sin ceros a la izquierda
        glyph = kArFont[(iv / pw) % 10];
    }
    uint bit = 14 - (cy * 3 + cx);
    return ((glyph >> bit) & 1) != 0;
}

// v82: altura real de la camara. ToWorld().y se repite cada 1024 bloques; el suelo del mundo normal esta entre -64 y 320,
// asi que con la distancia al suelo justo debajo se sabe cuantas "vueltas" hay.
static float g_arRealY = -1e9;
static float g_arGroundY = -1e9;   // 1.8: altura del suelo bajo la camara (para la niebla baja)
// 3.6: lo calcula un solo hilo por grupo (antes cada pixel lanzaba su rayo)
groupshared float3 gs_cloud;   // x = desplazamiento de nubes, y = altura real, z = suelo
float ArGroundRay(float3 dir, out float vdist)
{
    // 3.6: hasta 512 candidatos (con lluvia/nieve hay cientos de gotas entre la camara y el suelo y con 64 se rendia
    // antes de llegar: por eso a ~190-240 de altura, con lluvia, las nubes salian debajo)
    RayDesc r;
    r.Origin = g_view.viewOriginSteveSpace;
    r.Direction = dir;
    r.TMin = 0.05;
    r.TMax = 20000.0;
    RayQuery<RAY_FLAG_FORCE_NON_OPAQUE | RAY_FLAG_SKIP_PROCEDURAL_PRIMITIVES> q;
    q.TraceRayInline(SceneBVH, 0, INSTANCE_MASK_OPAQUE_OR_ALPHA_TEST_SECONDARY, r);
    int gc = 0;
    while (q.Proceed())
    {
        if (++gc > 512) { q.Abort(); break; }
        uint gf = objectInstances[q.CandidateInstanceIndex()].flags;
        if ((gf & kObjectInstanceFlagChunk) != 0) q.CommitNonOpaqueTriangleHit();
    }
    vdist = 0.0;
    if (q.CommittedStatus() != COMMITTED_TRIANGLE_HIT) return -1.0;
    vdist = -q.CommittedRayT() * dir.y;   // cuanto mas abajo esta lo que choco
    return 1.0;
}
// 3.7: sin suelo cargado: 1) las nubes cuadradas del juego (si estan encendidas, estan a ~190 de altura de verdad),
// 2) la memoria del cuadro anterior, 3) lo mas probable segun la altura que da ToWorld() (que da la vuelta cada 1024).
float ArCloudFallbackK(float aurY, out float src)
{
    src = 3.0;
    RayDesc r;
    r.Origin = g_view.viewOriginSteveSpace;
    r.TMin = 0.0;
    r.TMax = 4000.0;
    [unroll] for (int s = 0; s < 2; s++)
    {
        r.Direction = float3(0, s == 0 ? -1.0 : 1.0, 0);
        RayQuery<RAY_FLAG_FORCE_NON_OPAQUE | RAY_FLAG_SKIP_PROCEDURAL_PRIMITIVES> q;
        q.TraceRayInline(SceneBVH, 0, 0xFF, r);
        int c = 0;
        while (q.Proceed())
        {
            if (++c > 256) { q.Abort(); break; }
            if ((objectInstances[q.CandidateInstanceIndex()].flags & kObjectInstanceFlagClouds) != 0) q.CommitNonOpaqueTriangleHit();
        }
        if (q.CommittedStatus() == COMMITTED_TRIANGLE_HIT)
        {
            float cy = aurY + r.Direction.y * q.CommittedRayT();   // altura de la nube en coordenadas de ToWorld()
            return max(round((250.0 - cy) / AR_WORLD_WRAP), 0.0);
        }
    }
    if (gs_memOK && g_view.numFramesSinceTeleport > 2 && gs_mem[0].x > -1e8)
    {
        src = 4.0;
        return max(round((gs_mem[0].x - aurY) / AR_WORLD_WRAP), 0.0);   // la camara no se mueve 500 bloques en un cuadro
    }
    src = 6.0;
    return aurY < 330.0 ? 0.0 : 1.0;   // sin nada cargado: a 190-330 se mira al cielo; mas arriba de 330 sin suelo = muy alto
}
groupshared float gs_cloudSrc;
void ArComputeCloudOffset(int2 gpix, uint gi)
{
    if (gi == 0)
    {
    float aurY = ToWorld(g_view.viewOriginSteveSpace).y;
    float k = 0.0;
    bool groundOK = false;
    float groundY = -1e9;
    float vd;
    if (ArGroundRay(float3(0, -1, 0), vd) > 0.0)
    {   // PRIMERO el suelo (va entre -64 y 320): con la distancia al suelo la vuelta sale exacta
        k = max(round((vd + 128.0 - aurY) / AR_WORLD_WRAP), 0.0);
        groundOK = true;
        groundY = aurY - vd;
    }
    bool fogOK = false;
    float kFog = 0.0;
    if (abs(g_view.heightToFogScale) > 1e-7)
    {
        float fogY = (g_view.viewOriginSteveSpace.y * g_view.heightToFogScale + g_view.heightToFogBias) / g_view.heightToFogScale;
        kFog = max(round((fogY - aurY) / AR_WORLD_WRAP), 0.0);
        fogOK = !isnan(fogY) && !isinf(fogY) && abs(fogY - (aurY + kFog * AR_WORLD_WRAP)) < 400.0;
    }
    float src = 1.0;   // 3.7 (panel, fila 17): 1 suelo, 2 rayos inclinados, 3 nubes del juego, 4 memoria, 5 niebla, 6 supuesto
    if (!groundOK)
    {
        if (!fogOK)
        {
            // 3.6: 4 rayos inclinados (algo de mundo a los lados). Si NADA del mundo esta cargado debajo, estas muy
            // arriba (el juego solo carga el suelo a ~100-300 bloques): "arriba de las nubes" (a 1500 salian encima)
            bool any = false;
            [unroll] for (int t = 0; t < 4; t++)
            {
                float a = t * 1.5708 + 0.785;
                if (!any && ArGroundRay(normalize(float3(cos(a), -1.0, sin(a))), vd) > 0.0)
                {
                    k = max(round((vd + 128.0 - aurY) / AR_WORLD_WRAP), 0.0);
                    any = true;
                }
            }
            if (!any) k = ArCloudFallbackK(aurY, src);
            else src = 2.0;
        }
        else { src = 5.0; k = kFog; }
    }
    float realY = aurY + k * AR_WORLD_WRAP;
    gs_cloud = float3(max(floor(realY / AR_CLOUD_REPEAT), 0.0) * AR_CLOUD_REPEAT - k * AR_WORLD_WRAP, realY, groundY);
    gs_cloudSrc = src;
    }
    GroupMemoryBarrierWithGroupSync();
    g_arCloudOff = gs_cloud.x;
    g_arRealY = gs_cloud.y;
    g_arGroundY = gs_cloud.z;
}
// 4.0: olas como el video de referencia de Abner (agua clara con rizos suaves y alargados que corren con la corriente).
// Ruido de gradiente con su pendiente exacta: 1 calculo por capa (antes 4 por capa). WaterNormal queda igual para el End.
float2 ArHash22(float2 p)
{
    float3 a = frac(p.xyx * float3(0.1031, 0.1030, 0.0973));
    a += dot(a, a.yzx + 33.33);
    return frac((a.xx + a.yz) * a.zy) * 2.0 - 1.0;
}
float2 ArNoiseSlope(float2 p)
{
    float2 i = floor(p), f = frac(p);
    float2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    float2 du = 30.0 * f * f * (f * (f - 2.0) + 1.0);
    float2 ga = ArHash22(i), gb = ArHash22(i + float2(1, 0)), gc = ArHash22(i + float2(0, 1)), gd = ArHash22(i + float2(1, 1));
    float va = dot(ga, f), vb = dot(gb, f - float2(1, 0)), vc = dot(gc, f - float2(0, 1)), vd = dot(gd, f - float2(1, 1));
    return ga + u.x * (gb - ga) + u.y * (gc - ga) + u.x * u.y * (ga - gb - gc + gd) + du * (u.yx * (va - vb - vc + vd) + float2(vb, vc) - va);
}
// 4.2: olas que vienen de 5 lados, se cruzan y chocan entre si, con frentes curvos. Sin ningun centro (en la 4.1 cada
// 3.5 bloques nacia un circulo y parecia que algo golpeaba el agua)
#define AR_CROSS_SLOPE 0.13   // fuerza de estas olas (0 = apagadas)
float2 ArCrossSlope(float2 xz, float t)
{
    float2 g = 0.0;
    [unroll] for (int k = 0; k < 5; k++)
    {
        float a = 0.3 + 1.257 * k + 0.35 * sin(k * 2.7);
        float2 dv = float2(cos(a), sin(a));
        float K = 6.2832 / (0.62 + 0.16 * k);   // de 0.6 a 1.3 bloques entre ola y ola
        float2 q = xz + 0.5 * float2(sin(xz.y * 0.95 + t * 0.33 + k * 2.1), sin(xz.x * 0.85 - t * 0.29 + k * 1.3));
        float am = 0.55 + 0.45 * sin((xz.y * dv.x - xz.x * dv.y) * 0.6 + dot(xz, dv) * 0.35 - t * 0.6 + k * 2.4);   // cada ola crece y se apaga por zonas
        g += dv * (sin(dot(q, dv) * K - t * (4.2 + 0.21 * K) + k * 1.7) * am);
    }
    return g * AR_CROSS_SLOPE;
}
#define AR_RIVER_SLOPE4 0.36   // inclinacion de los rizos (mas = mas marcados)
float3 ArRiverNormal(float2 xz, float dist, float dy)
{
    float t = g_view.time;
    const float2 fl = float2(0.8, 0.6), pe = float2(-0.6, 0.8);   // corriente y su perpendicular
    // tamano de un pixel sobre el agua: las capas mas chicas que ~2 pixeles se apagan (a lo lejos no brillan ni tiemblan)
    float px = dist * 2.0 * g_view.tanHalfFovY / g_view.displayResolution.y / max(abs(dy), 0.03);
    float2 q = float2(dot(xz, fl), dot(xz, pe));
    q += 0.35 * float2(sin(q.y * 0.55 + t * 0.21), sin(q.x * 0.40 - t * 0.17));   // lineas curvas, no rectas
    float2 g = 0.0;
    float fr = 1.3, am = 0.50;
    [unroll] for (int k = 0; k < 3; k++)
    {
        float2 st = fr * float2(0.45, 1.0);   // alargadas a lo largo de la corriente
        float vis = saturate(1.5 - 2.0 * px * fr);
        if (vis > 0.0) g += ArNoiseSlope(q * st - float2(t * (0.40 + 0.22 * k), t * (k == 1 ? -0.16 : 0.13)) + 17.3 * k) * float2(0.45, 1.0) * (am * vis);
        fr *= 2.17; am *= 0.72;
    }
    float2 grad = (g.x * fl + g.y * pe) * AR_RIVER_SLOPE4;
    float rv = saturate(1.5 - 2.5 * px);
    if (rv > 0.0) grad += ArCrossSlope(xz, t) * rv;
    return normalize(float3(-grad.x, 1.0, -grad.y));
}
// 4.0: agua mas transparente. El color del agua lo da el juego (su absorcion por bloque de agua): se mide cuanta agua hay
// hasta el fondo y se quita parte de esa absorcion. Solo multiplica: lo oscuro sigue oscuro (de noche no brilla)
#define AR_WATER_CLEAR 0.55   // 0 = como el juego, 1 = sin absorcion
float3 ArClearWater(float3 col, float3 pos, float3 d)
{
    float3 ext = g_view.mediaExtinction[MEDIA_TYPE_WATER].rgb;
    if (!ArFinite3(ext) || Max3(ext) <= 0.0) return col;
    RayDesc r;
    r.Origin = pos; r.Direction = refract(d, float3(0, 1, 0), 1.0 / 1.33); r.TMin = 0.02; r.TMax = 14.0;
    if (dot(r.Direction, r.Direction) < 0.5) return col;
    RayQuery<RAY_FLAG_CULL_NON_OPAQUE | RAY_FLAG_SKIP_PROCEDURAL_PRIMITIVES> q;   // solo bloques solidos (las plantas dejarian su cuadro)
    q.TraceRayInline(SceneBVH, 0, INSTANCE_MASK_OPAQUE_OR_ALPHA_TEST_CHUNKS, r);
    q.Proceed();
    if (q.CommittedStatus() != COMMITTED_TRIANGLE_HIT) return col;   // hondo: igual
    float t = q.CommittedRayT();
    float k = AR_WATER_CLEAR * (1.0 - smoothstep(5.0, 14.0, t)) * (1.0 - pow(1.0 - saturate(-d.y), 5.0));
    return col * min(exp(clamp(ext, 0.0, 2.0) * t * k), 2.5);
}

// v89: nubes volumetricas de Aurora dentro de los reflejos (agua, hielo, metales, vidrio liso).
// El reflejo lo dibuja el RTX del juego con su propio cielo (sin nuestras nubes); aqui, si el rayo reflejado
// ve cielo, se ponen encima las nubes de Aurora con la fuerza del reflejo de esa superficie.
#define AR_HYB_REFL_CLOUDS 1
#define AR_HYB_REFL_ROUGH  0.30   // superficies mas asperas que esto no reciben nubes en el reflejo
float3 ArHybReflClouds(float3 col, float3 o, float3 d, HitInfo hit, float dist)
{
    float far = ArFarFade(dist);
    if (far <= 0.0) return col;
    ObjectInstance obj = objectInstances[hit.objectInstanceIndex];
    bool water = hit.materialType == MATERIAL_TYPE_WATER;
    if (!water && (obj.flags & kObjectInstanceFlagChunk) == 0) return col;
    GeometryInfo gi = GetGeometryInfo(hit, obj);
    float3 n = water ? float3(0, 1, 0) : normalize(gi.modelSpaceGeometryNormal);
    if (dot(n, d) > 0) n = -n;
    // 3.9: en el agua el reflejo de las nubes usa la misma superficie con olas que ArHybWaves (antes plana: un espejo
    // liso encima tapaba las olas)
    if (water && dist < 220.0)
        n = normalize(lerp(float3(0, 1, 0), ArRiverNormal(ToWorld(o + d * dist).xz, dist, d.y), 0.65 * saturate(1.0 - dist / 220.0)));
    float rough = 0, metal = 0; float3 alb = 1;
    float3 R = reflect(d, n);
    if (water) R.y = abs(R.y);   // una ola no refleja hacia abajo (igual que ArHybWaves)
    if (R.y < 0.03) return col;   // 4.0: antes de leer la textura (mas FPS)
    if (!water)
    {
        SurfaceInfo si = MaterialVanilla(hit, gi, obj);
        rough = si.roughness; metal = si.metalness; alb = si.color;
        if (rough > AR_HYB_REFL_ROUGH) return col;
    }
    float cosV = saturate(dot(-d, n));
    float fres = 0.02 + 0.98 * pow(1.0 - cosV, 5.0);
    float F = lerp(fres, 1.0, metal) * saturate(1.0 - rough / AR_HYB_REFL_ROUGH) * (water ? 1.0 : 0.9);
    F = max(F - 0.03, 0.0) * far;   // 4.0: menos del 3 % no se nota: sin rayo ni nubes (mirando el agua desde arriba)
    if (F <= 0.0) return col;
    float3 pos = o + d * dist + (water ? float3(0, 0.03, 0) : n * 0.03);
    float rt; HitInfo rh;
    if (!ArHybTrace(pos, R, 10000.0, rt, rh)) return col;    // lo reflejado no es cielo
    float T;
    float3 scat = CloudsMarch(pos, R, 10000.0, T);
    float3 tint = lerp(1.0.xxx, alb, metal);
    float3 res = col * lerp(1.0, T, F) + scat * gs_scale * gs_ratioC * F * tint;
    return (any(isnan(res)) || any(isinf(res))) ? col : res;
}

// 1.8: OLAS suaves en la superficie del agua (solo vista desde fuera; bajo el agua no se toca).
// El juego dibuja el agua; aqui se mueve lo que se ve en ella con olas animadas (como mirar un lago con viento)
// y el cielo reflejado se aclara/oscurece con cada ola.
#define AR_HYB_WAVES       1   // 2.9: otra vez en el shader, ahora sin arrastrar orillas (sirve con cualquier pack)
#define AR_HYB_WAVE_PX     14.0   // cuanto se deforma lo que se ve en el agua (3.0: escala nueva, de cerca ~4-5 pixeles)
#define AR_HYB_WAVE_SKY    0.45   // fuerza de las franjas claras/oscuras del cielo en las olas (3.1: otra vez 0.55)
// 3.1: rayo visible (como en el video de referencia de Abner): una linea delgada en zigzag con resplandor, del cielo
// hasta el horizonte, con una rama. Sale con los rayos propios de la tormenta o cuando el juego hace su destello.
float ArBoltPath(float e, float seed)
{
    return (ValueNoise(float2(e * 6.0, seed)) - 0.5) * 0.060 + (ValueNoise(float2(e * 17.0, seed + 3.1)) - 0.5) * 0.025
         + (ValueNoise(float2(e * 45.0, seed + 7.3)) - 0.5) * 0.010;
}
float3 ArBolt(float3 d)
{
    float2 at;
    float f = ArStormFlash(at);
    float seed = floor(g_view.time / 1.7);
    if (f <= 0.0)
    {
        f = LightningFlash();   // destello del juego (sin tormenta propia)
        if (f <= 0.0) return 0;
        float ang = floor(g_view.time * 0.5) * 2.3999;
        at = float2(cos(ang), sin(ang)) * 450.0;
        seed = floor(g_view.time * 0.5) + 50.0;
    }
    if (d.y < -0.02) return 0;
    float D = max(length(at), 50.0);
    float top = clamp((AR_CLOUD_BASE - ToWorld(g_view.viewOriginSteveSpace).y) / D, 0.08, 0.35);
    float e = d.y / top;                         // 0 = horizonte, 1 = donde sale de las nubes
    if (e > 1.1) return 0;
    float dp = atan2(d.z, d.x) - atan2(at.y, at.x);
    dp -= 6.2832 * round(dp / 6.2832);
    float k = top / 0.25;                        // mas lejos = mas chico
    float px = 2.0 * g_view.tanHalfFovY / g_view.displayResolution.y;   // un pixel en radianes
    float w = abs(dp - ArBoltPath(e, seed) * k);
    float a = exp(-0.5 * (w / px) * (w / px)) + exp(-w / (px * 22.0)) * 0.10;
    // rama: sale a 2/3 de altura y baja hacia un lado
    float side = frac(seed * 0.618) > 0.5 ? 1.0 : -1.0;
    if (e < 0.66 && e > 0.25)
    {
        float wb = abs(dp - (ArBoltPath(0.66, seed) + (0.66 - e) * 0.12 * side + ArBoltPath(e, seed + 11.0) * 0.4) * k);
        a += (exp(-0.5 * (wb / px) * (wb / px)) * 0.55 + exp(-wb / (px * 18.0)) * 0.05) * smoothstep(0.25, 0.4, e);
    }
    a *= smoothstep(-0.05, 0.05, e) * (1.0 - smoothstep(0.85, 1.1, e));
    return float3(0.85, 0.82, 1.0) * a * f;
}

float3 ArHybWaves(float3 col, int2 p, float3 o, float3 d, float dist)
{
    if (dist > 220.0) return col;
    float near = saturate(1.0 - dist / 220.0) * lerp(0.35, 1.0, DayFactor());   // 1.9: de noche mas suaves
    float3 wp = ToWorld(o + d * dist);
    float3 rn = ArRiverNormal(wp.xz, dist, d.y);
    float3 n = normalize(lerp(float3(0, 1, 0), rn, 0.65));
#if AR_HYB_PUDDLES
    if (g_arWaterRain > 0.0) { float2 rp = ArRainRipple(wp.xz) * g_arWaterRain * AR_WAVE_RAIN; n = normalize(n + float3(rp.x, 0.0, rp.y)); }
#endif
    // 3.0: de cerca casi no se movia (menos de 1 pixel): ahora crece al acercarse
    float2 off = n.xz * AR_HYB_WAVE_PX * near * clamp(30.0 / max(dist, 1.0), 0.3, 6.0);
    col = ArWaterShift(col, p, int2(round(off)), o, 0.75);
    col = ArClearWater(col, o + d * dist, d);   // 4.0: mas transparente
    float3 R0 = reflect(d, float3(0, 1, 0));
    float3 R = reflect(d, n);
    R.y = abs(R.y);
    float fres = max(0.02 + 0.98 * pow(1.0 - saturate(dot(-d, n)), 5.0), 0.07);   // 3.1: de cerca tambien se notan
    float3 dSky = (SkyBase(R) - SkyBase(R0)) * gs_scale * fres * AR_HYB_WAVE_SKY * near;
    // 1.9: junto al reflejo del sol/luna la resta dejaba un disco negro: ahi no se ponen franjas
    float sunNear = max(dot(R0, getTrueDirectionToSun()), dot(R0, getTrueDirectionToMoon()));
    dSky *= 1.0 - smoothstep(0.80, 0.95, sunNear);
    // nunca oscurece mas de un 35 %; 4.2: ni aclara mas que la luz que ya hay (en una cueva oscura no aparece cielo)
    dSky = clamp(dSky, -col * 0.35, Luma(col) * 0.6);
    float3 res3 = max(col + dSky, 0.0);
    // 3.3: de cerca cada ola un poco mas clara o mas oscura segun hacia donde se inclina (con el color del propio pack)
    res3 *= 1.0 + AR_WAVE_TINT * dot(n.xz, float2(0.6, 0.8)) * saturate(1.0 - dist / 48.0);
    // 3.1: brillitos del sol en cada ola (como el lago del video de referencia); sin lluvia y solo si el sol se ve
    float3 Ls = getTrueDirectionToSun();
    if (Ls.y > 0.02 && ArRainLevel() < 0.5 && !isMoonPrimaryLight())
    {
        float3 Rn = reflect(d, rn);
        float g = pow(saturate(dot(Rn, Ls)), 900.0) * 30.0 + pow(saturate(dot(Rn, Ls)), 120.0) * 0.6;
        if (g > 0.001 && TraceVisibility(o + d * (dist - 0.05), Ls, 512.0) > 0.5)
        {
            float3 L2; float3 lc = PrimaryLightColor(L2);
            res3 += lc * g * ArSunScale() * near * AR_WAVE_GLINT * (1.0 - ArRainLevel() * 2.0);
        }
    }
    return ArFinite3(res3) ? res3 : col;
}

[numthreads(16, 16, 1)]
void CopyToFinal(
    uint3 dispatchThreadID : SV_DispatchThreadID,
    uint3 groupThreadID : SV_GroupThreadID,
    uint groupIndex : SV_GroupIndex,
    uint3 groupID : SV_GroupID
    )
{
    // 5 dic: SEGURO contra la pantalla morada al guardar y salir. En esos cuadros el juego llama a este paso con datos
    // viejos (el mundo ya borrado) y cualquier rayo traba la tarjeta. Cada bloque de 16x16 deja una marca en la memoria
    // de posicion del juego (u33, dos pixeles por el tablero); el juego la borra al dibujar un cuadro de verdad.
    // Si la marca sigue ahi, el cuadro es viejo: se copia la imagen del juego sin trazar nada.
    {
        int2 mres = int2(g_view.renderResolution) - 1;
        int2 mp0 = clamp(int2(groupID.xy) * 16 * int2(g_view.renderResolution) / max(int2(g_view.displayResolution), 1), int2(0, 0), mres);
        int2 mp1 = clamp(mp0 + int2(1, 0), int2(0, 0), mres);
        if (groupIndex == 0)
            gs_live = !(outputPrimaryWorldPosition[mp0].w == AR_STALE_MARK && outputPrimaryWorldPosition[mp1].w == AR_STALE_MARK);
        GroupMemoryBarrierWithGroupSync();
        bool live = gs_live;
        GroupMemoryBarrierWithGroupSync();
        if (groupIndex == 0)
        {
            float4 a0 = outputPrimaryWorldPosition[mp0]; a0.w = AR_STALE_MARK; outputPrimaryWorldPosition[mp0] = a0;
            float4 a1 = outputPrimaryWorldPosition[mp1]; a1.w = AR_STALE_MARK; outputPrimaryWorldPosition[mp1] = a1;
        }
        if (!live)   // igual para todo el bloque: salir aqui no rompe las barreras de abajo
        {
            if (all(dispatchThreadID.xy < g_view.displayResolution))
                outputBufferFinal[int2(dispatchThreadID.xy)] = float4(ArVanillaColor(int2(dispatchThreadID.xy)), 0);
            return;
        }
    }
    ArMemRead(groupIndex);   // 3.7: memoria entre cuadros (todos los hilos: tiene barrera)
    ArMemWeather();          // 3.8: lluvia (rayos propios) y aurora suave; antes de todo lo que dibuja cielo
    if (HasSun()) ArComputeCloudOffset(int2(groupID.xy) * 16, groupIndex);   // v82: antes de todo lo que dibuja nubes
    gs_scale = 1.0;
    gs_ratioC = 1.0;
    gs_sunVis = 0.0;
    gs_wet = 0.0;
    gs_skyIrr = 0.0;
    bool arWriter = all(groupID.xy == 0);
    if (HasSun()) ArSkyScaleGroup(groupIndex, arWriter);
#if AR_HAND_LIGHT
    ArHandLightGroup(groupIndex, arWriter);   // todos los hilos (tiene barreras)
#endif
    // 3.8: el grupo (0,0) guarda la memoria: altura, inicio de la lluvia (rayos propios), aurora, mano, panel
    if (groupIndex == 0 && arWriter && ArMemDims())
    {
        outputBufferReferencePathTracer[int2(0, 0)] = float4(g_arRealY, AR_MEM_MAGIC, ArMemFrame(), g_view.time);
        outputBufferReferencePathTracer[int2(1, 0)] = float4(g_arRainStart, g_arAuroraK, gs_mem[1].z, AR_MEM_MAGIC);
        outputBufferReferencePathTracer[int2(2, 0)] = gs_mem[2];
        outputBufferReferencePathTracer[int2(3, 0)] = gs_mem[3];
        outputBufferReferencePathTracer[int2(4, 0)] = gs_mem[4];
        outputBufferReferencePathTracer[int2(5, 0)] = gs_mem[5];   // 4.0: faltaba (la mano no recordaba su objeto)
        [unroll] for (int ms = 6; ms < AR_MEM_N; ms++) outputBufferReferencePathTracer[int2(ms, 0)] = gs_mem[ms];
    }
    // v72: todos los hilos del grupo (antes de salir)
    if (any(dispatchThreadID.xy >= g_view.displayResolution)) return;
    int2 p = int2(dispatchThreadID.xy);
    g_arPixel = dispatchThreadID.xy;
    g_arGRJitter = 0.5;   // sin filtro despues: rayos de sol sin patron de puntos

    float3 col = ArVanillaColor(p);   // imagen terminada del RTX original

    float3 o = g_view.viewOriginSteveSpace;
    float3 d = ArCameraDir(float2(p));
    bool under = g_view.cameraIsUnderWater != 0 || g_view.cameraIsUnderLava != 0;

    bool isEnd = AR_HYB_END && IsEnd();
    bool overworld = HasSun() && !under;
    float sunK = ArSunScale();
    float dist = 10000.0;
    bool sky = false;
    HitInfo hit = (HitInfo)0;
    if (overworld) sky = ArHybTrace(o, d, 10000.0, dist, hit);
    // v72: vidrio que el juego dibuja negro (vidrio de Patrix): si detras del vidrio hay cielo, se pone el cielo de Aurora
    bool glass = false;
    if (overworld && !sky && hit.materialType == MATERIAL_TYPE_ALPHA_BLEND && hit.rayT < 64.0)
    {
        float3 go = o + d * (hit.rayT + 0.02);
        float gd; HitInfo gh;
        bool gs = false;
        [loop] for (int gl = 0; gl < 3; gl++)
        {
            gs = ArHybTrace(go, d, 10000.0, gd, gh);
            if (gs || gh.materialType != MATERIAL_TYPE_ALPHA_BLEND) break;
            go += d * (gd + 0.02);
        }
        if (gs) { sky = true; glass = true; }
    }

    // el render de Aurora se llama en UN solo lugar: el End completo (el mundo normal ya no lo usa: mas FPS)
    if (isEnd)
    {
        RayDesc rd;
        rd.Origin = o; rd.Direction = d; rd.TMin = 0; rd.TMax = 10000;
        float hd; float3 hm;
        g_arSkyFull = true;    // 3.3: estrellas, aurora boreal y arcoiris solo aqui (cielo de verdad)
        float3 s = RenderRay(rd, hd, hm);
        g_arSkyFull = false;
        float k = sunK * AR_HYB_END_K;   // End: luz del agujero negro
        if (all(s >= 0.0) && !any(isinf(s)) && k > 0.0) col = s * k;
    }
    else if (AR_HYB_SKY && sky)
    {
        // 4.0: se queda el cielo del juego (amanecer, atardecer, noche, sol, luna, estrellas) y encima van nubes, aurora,
        // arcoiris y rayos. Con el sol alto se pasa poco a poco al azul de Aurora, menos junto al horizonte (ahi el juego
        // desvanece el mundo con SU cielo: si fuera otro color se veria el contorno)
        float3 sunD = getTrueDirectionToSun();
        float3 base = SkyBase(d) * gs_scale;
        float dayW = glass ? 0.0 : smoothstep(0.25, 0.60, sunD.y) * smoothstep(0.02, 0.25, d.y);
        // 4.1: el sol y la luna del juego son un cuadro de 32 pixeles (al amanecer y al atardecer se veia gigante): se tapan con
        // el color del propio cielo del juego a esa altura y encima va el sol / la luna redondos
        float quadW = glass ? 0.0 : max(ArSunQuadW(d), ArMoonQuadW(d));
        // 4.9: lo que el cielo del juego tiene de mas sobre su color normal a esa altura = rayos de sol y bruma de la niebla del
        // pack. Al pasar al azul de Aurora (dayW) se borraban: se vuelven a sumar (fuera del cuadro del sol, que no debe volver)
        float3 fogEx = max(col - ArGameSky(d.y, col), 0.0) * (1.0 - quadW);
        if (quadW > 0.0) col = lerp(col, ArGameSky(d.y, d.y < 0.0 ? col : base), quadW) + ArSunMoon(d) * gs_scale;
        float3 tint = 1.0;
        if (glass)
        {   // detras de vidrio: el juego ya lo tine; algunos packs lo dibujan negro
            col = max(col, base * 0.5);
            tint = saturate(col / max(base, 1e-6));
        }
        float3 c = lerp(col, base, dayW);
        if (ArFinite3(fogEx)) c += fogEx * (dayW * AR_HYB_FOG_KEEP);
        if (g_arAuroraK > 0.001) c += ArAurora(d) * (g_arAuroraK * gs_scale) * tint;
        c += ArRainbow(d, sunD) * (max(Luma(base), 0.08 * gs_scale) * 4.0) * tint;
        float cT;
        float3 cs = CloudsMarch(o, d, 60000.0, cT);
        c = c * cT + cs * (gs_scale * gs_ratioC) * tint;
        if (ArRainLevel() > 0.3) c += ArBolt(d) * gs_skyIrr * AR_BOLT_K * tint;   // 3.1: rayo visible
        if (ArFinite3(c)) col = max(c, 0.0);
    }
    else if (overworld)
    {
        // 4.2: olas, gotas y nubes reflejadas solo en la superficie del agua. En los costados (agua que cae) se estiraban en
        // franjas azules y verdes: ahi se queda el agua del juego
        bool waterTop = false;
        if (hit.materialType == MATERIAL_TYPE_WATER)
            waterTop = abs(normalize(GetGeometryInfo(hit, objectInstances[hit.objectInstanceIndex]).modelSpaceGeometryNormal).y) > 0.5;
#if AR_HYB_PUDDLES
        if (waterTop) col = ArHybRainOnWater(col, p, o, d, dist);   // 2.7: gotas en el agua
#endif
        // v74: portal del End en el mundo normal: el juego lo dibuja negro; se pone el espacio con estrellas de Aurora
        if (hit.materialType == MATERIAL_TYPE_OPAQUE && dist < 256.0)
        {
            ObjectInstance pobj = objectInstances[hit.objectInstanceIndex];
            float3 ppos = o + d * dist;
            float3 pwp = ToWorld(ppos);
            if ((pobj.flags & kObjectInstanceFlagChunk) != 0 && d.y < -0.05 && abs(frac(pwp.y) - 0.75) < 0.03)
            {
                GeometryInfo pgi = GetGeometryInfo(hit, pobj);
                if (abs(pgi.modelSpaceGeometryNormal.y) > 0.9)
                {
                    SurfaceInfo psi = MaterialVanilla(hit, pgi, pobj);
                    if (Max3(psi.color) < 0.05) col = PortalSpace(pwp, d) * gs_scale * AR_HYB_PORTAL_K;
                }
            }
        }
#if AR_HYB_WAVES
        if (waterTop) col = ArHybWaves(col, p, o, d, dist);
#endif
#if AR_HYB_PUDDLES
        col = ArHybRain(col, p, o, d, hit);
#endif
#if AR_HYB_REFL_CLOUDS
        if (hit.materialType != MATERIAL_TYPE_ALPHA_TEST && (waterTop || hit.materialType != MATERIAL_TYPE_WATER)) col = ArHybReflClouds(col, o, d, hit, dist);
#endif
#if AR_HAND_LIGHT
        // 3.5: luz de lo que tienes en la mano (sin rayo de sombra: la mano esta junto a la camara y lo que ves lo "ve" ella)
        if (gs_hand.a > 0.0 && dist < AR_HAND_RANGE && dist > 0.6 && hit.materialType != MATERIAL_TYPE_WATER)
        {
            ObjectInstance ho = objectInstances[hit.objectInstanceIndex];
            GeometryInfo hg = GetGeometryInfo(hit, ho);
            SurfaceInfo hs = MaterialVanilla(hit, hg, ho);
            float3 tl = gs_handPos - (o + d * dist);
            float dl = max(length(tl), 1e-3);
            float3 hn = normalize(hg.modelSpaceGeometryNormal);   // shortcut: en bloques del mundo es la normal real; en lo demas se usa 0.7
            if (dot(hn, d) > 0.0) hn = -hn;
            float ndl = (ho.flags & kObjectInstanceFlagChunk) != 0 ? saturate(dot(hn, tl / dl)) : 0.7;
            float win = saturate(1.0 - (dl / AR_HAND_RANGE) * (dl / AR_HAND_RANGE));
            // misma formula que las lamparas de Aurora (600 x 0.06 = antorcha), en las unidades del juego (ArSunScale)
            float3 add = hs.color * gs_hand.rgb * (gs_hand.a * AR_HAND_I * AR_SUN_SCALE_LOW) * ndl * win * win / (dl * dl + 1.0);
            if (ArFinite3(add)) col += max(add, 0.0);
        }
#endif
        // 4.0: sin niebla de lluvia ni orilla propias (brillaban de lejos): el juego desvanece el mundo con su propio cielo
        // v79: nubes vistas desde arriba (o entre la camara y el suelo): antes solo se dibujaban donde se veia cielo,
        // asi que al subir encima de ellas desaparecian sobre el terreno y "reaparecian" mas arriba
        if (ToWorld(o).y > AR_CLOUD_BASE - 50.0)
        {
            float cT;
            float3 cs = CloudsMarch(o, d, dist, cT);
            if (all(cs >= 0.0) && !any(isinf(cs)) && cT >= 0.0) col = col * cT + cs * gs_scale * gs_ratioC;
        }
#if AR_HYB_GODRAYS
        float3 gr = GodRays(o, d, dist);
        if (all(gr >= 0.0) && !any(isinf(gr))) col += gr * sunK * AR_HYB_GODRAY_K;
#endif
    }

    if (overworld)
    {
#if AR_HYB_GLARE
        // destello del sol: halo suave + reflejos de lente, solo si el sol se ve desde la camara
        float3 Ls = getTrueDirectionToSun();
        float4 scs = mul(float4(o + Ls * 1000.0, 1), g_view.viewProj);
        if (scs.w > 0.0 && Ls.y > -0.02 && gs_sunVis > 0.5)
        {
            float2 res = g_view.displayResolution;
            float2 sunUV = (scs.xy / scs.w) * float2(0.5, -0.5) + 0.5;
            float2 uv = (float2(p) + 0.5) / res;
            float2 asp = float2(res.x / res.y, 1.0);
            float dS = length((uv - sunUV) * asp);
            float3 L2; float3 lcs = PrimaryLightColor(L2);
            float glare = exp(-dS * 9.0) * 0.5 + exp(-dS * 3.0) * 0.15;
            float ghosts = 0;
            [unroll] for (int g = 1; g <= 3; g++)
            {
                float2 gp = 0.5 + (0.5 - sunUV) * (0.35 * g);
                float gd = length((uv - gp) * asp);
                ghosts += exp(-pow(gd * (18.0 + g * 6.0), 2.0)) * (0.12 / g);
            }
            col += lcs * (glare + ghosts) * 0.25 * (1.0 - ArRainLevel()) * sunK * AR_HYB_GODRAY_K;
        }
#endif
    }

    if (any(isnan(col)) || any(isinf(col))) col = ArVanillaColor(p);
#if AR_DIAG_NUMBERS
    if (g_view.nightVisionLevel > 0.0)
    {
        float3 cw = ToWorld(g_view.viewOriginSteveSpace);
        // 2.8: filas 6-8 = lluvia que manda el juego (rainLevel, surfaceWetness) y charcos de Aurora (gs_wet), x1000
        // 2.9: fila 9-10 = inicio y final del desvanecido del juego (bloques), 11 = renderDistance, 12 = memoria de
        // charcos del cuadro anterior x1000 (2000-3000 = la memoria funciona; 0 o 1000 = el juego la borra)
        float2 dsb = g_view.distanceFadeScaleBias;
        float dsx = abs(dsb.x) > 1e-6 ? dsb.x : 1e-6;
        // 3.0: fila 13 = color de cielo del juego x1000 (sube de golpe con cada rayo), 14 = tormenta x1000
        float vals[20] = { gs_mem[6].z, gs_ratioC * 1000.0, (gs_memOK ? gs_mem[5].w : -1.0), gs_scale * 1000.0, ArSunScale() * 1000.0,
                          g_view.rainLevel * 1000.0, g_view.surfaceWetness * 1000.0, gs_wet * 1000.0,
                          -dsb.y / dsx, (1.0 - dsb.y) / dsx, g_view.renderDistance,
                          (gs_memOK ? gs_mem[4].x : -1.0), 0.0, g_arStorm * 1000.0,
                          getTrueDirectionToSun().y * 1000.0 + 1000.0,
                          g_view.primaryMediaAbsorption.b * 1e7, (HasSun() ? gs_cloudSrc : 0.0) + (gs_memOK ? 10.0 : 0.0), (gs_memOK ? gs_mem[4].y : -1.0),
                          g_arRealY > -1e8 ? g_arRealY : 0.0, g_arRainT >= 0.0 ? min(g_arRainT, 99999.0) : 99999.0 };
        [loop] for (int r = 0; r < 20; r++)
        {
            int2 org = int2(40, 200 + r * 42);
            int2 qq = p - org;
            if (qq.x >= -6 && qq.y >= -6 && qq.x < 9 * 24 + 6 && qq.y < 36) col = float3(0, 0, 0);   // fondo negro
            if (ArDiagNumber(p, org, vals[r])) col = r == 0 ? float3(4, 4, 0) : float3(4, 4, 4);
        }
    }
#endif
    outputBufferFinal[p] = float4(max(col, 0.0), 0.0);
}
