// =====================================================================================================
// Aurora RT - cielo del End: agujero negro, estrellas, nebulosa, galaxia y planetas
// 2.5: rehecho. El agujero negro ya no es un dibujo plano: se sigue cada rayo de luz mientras la gravedad
// lo dobla (como se hizo para Interstellar). La sombra, el disco que pasa por encima y por debajo, el anillo
// de fotones y las estrellas deformadas alrededor salen solos.
// Este archivo tambien compila como GLSL (visor mineRTX\aurora_lab\end_viewer): sin conversiones implicitas de
// numero a vector, sin pow() de vectores, sin [unroll] ni static, y solo letras ASCII.
// =====================================================================================================

#ifndef AR_LOOP
#define AR_LOOP [loop]
#endif

#define AR_END_BH_DIR     normalize(float3(0.75, 1.0, 0.75))
#define AR_END_BH_RS      0.403   // tamano de la sombra en el cielo (4.3: 40 % mas grande que 0.288; todo el agujero crece igual)
#define AR_END_LIGHT      float3(1.0, 0.80, 0.58) * 2.4   // luz calida del agujero negro
#define AR_END_AMBIENT    float3(0.075, 0.062, 0.050)     // relleno calido (sin morado)

// --- agujero negro (unidades: radio del horizonte = 1) ---
#define AR_BH_CAM_D    110.0    // que tan lejos esta la "camara" del agujero (4.4: mas lejos que el borde del disco; el tamano en el cielo no cambia)
#define AR_BH_INC      0.06     // que tan por encima del disco lo vemos (radianes; 0 = de canto)
#define AR_BH_ROLL     0.40     // giro del disco en el cielo (4.6: en diagonal, sube a la derecha, como la referencia)
#define AR_BH_RIN      2.4      // borde de adentro del disco
#define AR_BH_ROUT     84.0     // borde de afuera del disco a los lados (4.4: 4 veces la 4.3 (21); 4.2: 8.5)
#define AR_BH_ROUT_Z   10.6     // 4.3: borde de afuera hacia atras/adelante (arcos de arriba y abajo solo un poco mas grandes)
#define AR_BH_STEPS    320      // pasos maximos por rayo (4.4: disco mas largo)
#define AR_BH_QMAX     14.0     // hasta donde (en el cielo) se calcula la curva de la luz (4.4: hasta la punta del disco)
#define AR_END_PIXEL   0.0013   // 4.4: tamano de un pixel en el cielo (pantalla 1080p, ~70 grados) para suavizar los planetas
#define AR_BH_DOPPLER  0.12     // 0 = los dos lados del disco iguales; 1 = fisica real (un lado casi apagado)
#define AR_BH_SPIN     0.55     // velocidad de giro del borde de adentro (radianes por segundo)
#define AR_BH_BRIGHT   0.85
#define AR_BH_HAZE     0.0       // neblina brillante alrededor del disco (le da grosor)
#define AR_BH_GLOW     0.012     // 3.3: resplandor calido alrededor del disco (lo que alumbra la dimension)
#define AR_BH_BAND     2.4      // 4.5: banda de polvo del disco por delante (como en la imagen de referencia), brillo
#define AR_BH_BAND_W0  0.022    // 4.5: grosor de la banda junto al agujero (radianes)
#define AR_BH_BAND_W1  0.11     // 4.5: cuanto se ensancha hacia los lados (como si estuvieramos cerca)
#define AR_BH_HALO     0.07     // 4.5: resplandor blanco alrededor del aro
#define AR_BH_ZOOM     ((2.598 / AR_BH_CAM_D) / AR_END_BH_RS)

// ------------------------------------------------------------------ ruido
float BHHash(float2 i)
{
    uint2 q = uint2(int2(i) + 32768);
    uint h = q.x * 1597334677u ^ q.y * 3812015801u;
    h = (h ^ (h >> 16)) * 2246822519u;
    h ^= h >> 13;
    return float(h & 0xffffffu) / 16777215.0;
}

float BHHash3(float3 i)
{
    uint3 q = uint3(int3(i) + 32768);
    uint h = q.x * 1597334677u ^ q.y * 3812015801u ^ q.z * 2798796415u;
    h = (h ^ (h >> 16)) * 2246822519u;
    h ^= h >> 13;
    h *= 3266489917u;
    h ^= h >> 16;
    return float(h & 0xffffffu) / 16777215.0;
}

// ruido suave (curva de 5o grado: sin cuadros aunque hagas zoom con el catalejo)
float BHNoise(float2 p)
{
    float2 i = floor(p), f = p - i;
    float a = BHHash(i);
    float b = BHHash(i + float2(1.0, 0.0));
    float c = BHHash(i + float2(0.0, 1.0));
    float d = BHHash(i + float2(1.0, 1.0));
    f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    return lerp(lerp(a, b, f.x), lerp(c, d, f.x), f.y);
}

// igual, pero se repite cada 'period' celdas en x (para dar la vuelta al disco sin costura)
float BHNoiseP(float2 p, float period)
{
    float2 i = floor(p), f = p - i;
    float i0 = i.x - period * floor(i.x / period);
    float i1 = i0 + 1.0;
    if (i1 >= period) i1 -= period;
    float a = BHHash(float2(i0, i.y));
    float b = BHHash(float2(i1, i.y));
    float c = BHHash(float2(i0, i.y + 1.0));
    float d = BHHash(float2(i1, i.y + 1.0));
    f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    return lerp(lerp(a, b, f.x), lerp(c, d, f.x), f.y);
}

float BHNoise3(float3 p)
{
    float3 i = floor(p), f = p - i;
    f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    float a = BHHash3(i);
    float b = BHHash3(i + float3(1.0, 0.0, 0.0));
    float c = BHHash3(i + float3(0.0, 1.0, 0.0));
    float d = BHHash3(i + float3(1.0, 1.0, 0.0));
    float e = BHHash3(i + float3(0.0, 0.0, 1.0));
    float g = BHHash3(i + float3(1.0, 0.0, 1.0));
    float h = BHHash3(i + float3(0.0, 1.0, 1.0));
    float k = BHHash3(i + float3(1.0, 1.0, 1.0));
    return lerp(lerp(lerp(a, b, f.x), lerp(c, d, f.x), f.y), lerp(lerp(e, g, f.x), lerp(h, k, f.x), f.y), f.z);
}

// varias capas de ruido giradas entre si (detalle fino sin patron de cuadricula)
float PFbm(float2 p, int oct)
{
    float s = 0.0, a = 0.5, n = 0.0;
    AR_LOOP for (int i = 0; i < oct; i++)
    {
        s += BHNoise(p) * a;
        n += a;
        p = float2(p.x * 1.6 - p.y * 1.2, p.x * 1.2 + p.y * 1.6) + 3.7;
        a *= 0.5;
    }
    return s / n;
}

float EndFbm3(float3 p, int oct)
{
    float s = 0.0, a = 0.5, n = 0.0;
    AR_LOOP for (int i = 0; i < oct; i++)
    {
        s += BHNoise3(p) * a;
        n += a;
        p = float3(dot(p, float3(0.00, 0.80, 0.60)), dot(p, float3(-0.80, 0.36, -0.48)), dot(p, float3(-0.60, -0.48, 0.64))) * 2.03
          + float3(1.7, 9.2, 5.3);
        a *= 0.5;
    }
    return s / n;
}

// celdas (crateres, placas de lava): x = distancia al centro mas cercano, y = al segundo
float2 EndVoronoi3(float3 p)
{
    float3 i = floor(p), f = p - i;
    float d1 = 8.0, d2 = 8.0;
    AR_LOOP for (int cz = -1; cz <= 1; cz++)
    {
        AR_LOOP for (int cy = -1; cy <= 1; cy++)
        {
            AR_LOOP for (int cx = -1; cx <= 1; cx++)
            {
                float3 g = float3(float(cx), float(cy), float(cz));
                float3 o = float3(BHHash3(i + g), BHHash3(i + g + float3(31.0, 17.0, 7.0)), BHHash3(i + g + float3(13.0, 59.0, 23.0)));
                float3 dv = g + o - f;
                float dd = dot(dv, dv);
                if (dd < d1) { d2 = d1; d1 = dd; }
                else if (dd < d2) { d2 = dd; }
            }
        }
    }
    return float2(sqrt(d1), sqrt(d2));
}

void EndBasis(float3 C, out float3 X, out float3 Y)
{
    X = normalize(cross(abs(C.y) < 0.95 ? float3(0.0, 1.0, 0.0) : float3(1.0, 0.0, 0.0), C));
    Y = cross(C, X);
}

// gira v alrededor del eje a (unitario)
float3 EndRot(float3 v, float3 a, float ang)
{
    float c = cos(ang), s = sin(ang);
    return v * c + cross(a, v) * s + a * (dot(a, v) * (1.0 - c));
}

// ------------------------------------------------------------------ agujero negro
// xz = punto en el disco (solo su direccion importa): el borde de afuera es un ovalo, largo a los lados (x)
float BHProfile(float rr, float2 xz)
{
    float inner = smoothstep(AR_BH_RIN * 0.75, AR_BH_RIN * 1.15, rr);
    float re = rr * length(float2(xz.x * (AR_BH_ROUT_Z / AR_BH_ROUT), xz.y)) / max(length(xz), 1e-4);
    float outer = 1.0 - smoothstep(AR_BH_ROUT_Z * 0.35, AR_BH_ROUT_Z, re);
    float fall = rr < 8.5 ? pow(AR_BH_RIN / rr, 2.0) : pow(AR_BH_RIN / 8.5, 2.0) * pow(8.5 / rr, 1.1);   // 4.4: lejos baja mas despacio
    return inner * outer * fall;
}

// vetas del disco: muchas capas de ruido estiradas a lo largo de la orbita
float BHDiskPattern(float rr, float rot, float seed)
{
    float x = rot / 6.2831853;
    float s = 0.0, a = 0.5, n = 0.0;
    float N = 10.0, fr = 1.4;
    AR_LOOP for (int k = 0; k < 6; k++)   // 4.4: 6 capas (antes 5): vetas mas finas
    {
        s += a * BHNoiseP(float2(x * N + seed, rr * fr + seed * 1.7), N);
        n += a;
        a *= 0.58;
        N *= 2.0;
        fr *= 2.1;
    }
    return s / n;
}

// luz y opacidad del disco donde el rayo lo cruza
float4 BHDisk(float3 hp, float3 vdir, float t)
{
    float rr = length(hp.xz);
    if (rr < AR_BH_RIN * 0.75 || rr > AR_BH_ROUT) return float4(0.0, 0.0, 0.0, 0.0);
    float phi = atan2(hp.z, hp.x);
    // por dentro gira mas rapido (como un remolino). Dos capas que se cruzan suave cada 24 s: asi las vetas no se
    // estiran sin fin con el tiempo
    float om = AR_BH_SPIN * pow(AR_BH_RIN / rr, 1.5);
    float P = 24.0;
    float t1 = frac(t / P), t2 = frac(t / P + 0.5);
    float w1 = 1.0 - abs(2.0 * t1 - 1.0);
    float turb = BHDiskPattern(rr, phi - om * t1 * P, 0.0) * w1 + BHDiskPattern(rr, phi - om * t2 * P, 13.0) * (1.0 - w1);
    turb = saturate((turb - 0.5) * 1.8 + 0.5);
    float ringy = 0.92 + 0.08 * sin(rr * 7.0 + turb * 5.0);
    float dens = BHProfile(rr, hp.xz) * (0.55 + 0.9 * turb) * ringy;   // 4.5: vetas mas suaves (aro liso y brillante)
    // Doppler: el lado que viene hacia ti brilla mas y se ve mas blanco
    float beta = min(sqrt(0.5 / max(rr - 1.0, 0.3)), 0.7);
    float3 tang = float3(-hp.z, 0.0, hp.x) / rr;
    float mu = dot(tang, -normalize(vdir));
    float dop = sqrt(1.0 - beta * beta) / (1.0 - beta * mu);
    float gz = sqrt(max(1.0 - 1.0 / rr, 0.0));   // la gravedad le quita energia a la luz que sale de cerca
    float sh = dop * gz;
    float boost = lerp(1.0, sh * sh * sh, AR_BH_DOPPLER);
    // color por temperatura: blanco-amarillo por dentro, naranja, rojo por fuera
    float temp = saturate(pow(AR_BH_RIN / rr, 0.7) * (0.95 + 0.45 * AR_BH_DOPPLER * (sh - 0.8)));
    float3 cHot = float3(1.0, 0.97, 0.93), cMid = float3(1.0, 0.80, 0.58), cCold = float3(0.88, 0.48, 0.22);   // 4.5: blanco-crema como la referencia
    float3 c = temp > 0.5 ? lerp(cMid, cHot, temp * 2.0 - 1.0) : lerp(cCold, cMid, temp * 2.0);
    return float4(c * (dens * boost * 2.6), saturate(dens * 1.8));
}

// Sigue el rayo de luz de 'dir' alrededor del agujero negro.
// Devuelve la luz del disco; T = cuanto se ve lo de atras; bent = hacia donde termina mirando el rayo (lente)
float3 BHTrace(float3 dir, out float T, out float3 bent)
{
    T = 1.0;
    bent = dir;
    float3 B = AR_END_BH_DIR;
    float3 X, Y;
    EndBasis(B, X, Y);
    float facing = dot(dir, B);
    if (facing < 0.06) return float3(0.0, 0.0, 0.0);   // 4.4: el disco llega casi a 90 grados
    float2 q = float2(dot(dir, X), dot(dir, Y)) / facing;
    float ql = length(q);
    if (ql > AR_BH_QMAX) return float3(0.0, 0.0, 0.0);
    float cr = cos(AR_BH_ROLL), sr = sin(AR_BH_ROLL);
    float2 qr = float2(q.x * cr - q.y * sr, q.x * sr + q.y * cr);
    float si = sin(AR_BH_INC), ci = cos(AR_BH_INC);
    float3 fwd = float3(0.0, -si, ci);
    float3 rgt = float3(1.0, 0.0, 0.0);
    float3 upv = float3(0.0, ci, si);
    float3 p = float3(0.0, si, -ci) * AR_BH_CAM_D;
    float3 v = normalize(fwd + (rgt * qr.x + upv * qr.y) * AR_BH_ZOOM);
    float3 Lm = cross(p, v);
    float h2 = dot(Lm, Lm);
    float r2 = dot(p, p);
    float3 a = p * (-1.5 * h2 / (r2 * r2 * sqrt(r2)));
    float3 emis = float3(0.0, 0.0, 0.0);
    float t = g_view.time;
    bool captured = false;
    bool escaped = false;
    AR_LOOP for (int i = 0; i < AR_BH_STEPS; i++)
    {
        float r = length(p);
        float dt = clamp(0.06 * r, 0.02, 3.0);
        // cerca del disco, pasos mas cortos (para no saltarse su neblina)
        if (abs(p.y) < 1.0 && r < AR_BH_ROUT) dt = min(dt, 0.35);
        float3 pn = p + v * dt + a * (0.5 * dt * dt);
        float rn2 = dot(pn, pn);
        float3 an = pn * (-1.5 * h2 / (rn2 * rn2 * sqrt(rn2)));
        float3 vn = v + (a + an) * (0.5 * dt);
        // neblina alrededor del disco
        float rp = length(p.xz);
        float hh = 0.05 + 0.02 * rp;
        float hz = exp(-(p.y * p.y) / (hh * hh)) * BHProfile(max(rp, 0.5), p.xz);
        emis += float3(1.0, 0.55, 0.24) * (hz * dt * AR_BH_HAZE * T);
        // 3.3: resplandor: una neblina mucho mas ancha y suave que sigue la forma del disco (y su arco por la lente)
        float gw = 0.35 + 0.10 * rp;
        float gl = exp(-(p.y * p.y) / (gw * gw)) * BHProfile(max(rp, AR_BH_RIN * 0.9), p.xz);
        emis += float3(1.0, 0.62, 0.30) * (gl * dt * AR_BH_GLOW * T);
        // cruce con el disco
        if (p.y * pn.y < 0.0)
        {
            float f = p.y / (p.y - pn.y);
            float4 dk = BHDisk(lerp(p, pn, f), lerp(v, vn, f), t);
            emis += dk.rgb * T;
            T *= 1.0 - dk.a;
        }
        p = pn;
        v = vn;
        a = an;
        if (rn2 < 1.0) { captured = true; break; }
        if (rn2 > AR_BH_CAM_D * AR_BH_CAM_D * 1.7 && dot(p, v) > 0.0) { escaped = true; break; }
        if (T < 0.004) break;
    }
    if (captured || (!escaped && length(p) < 4.0)) T = 0.0;
    else
    {
        // lo de atras (estrellas, nebulosa) se ve girado hacia el agujero lo que la gravedad dobla la luz. Se usa la
        // formula del angulo (suave) y no la direccion final de los pasos: los pequenos errores de los pasos hacian
        // circulos en las estrellas. Lejos del agujero la lente se apaga del todo.
        float bimp = sqrt(h2);
        float aWeak = 2.0 / bimp + 2.945 / (bimp * bimp);
        float aStrong = -log(max(bimp / 2.598 - 1.0, 1e-4)) - 0.4002;
        aWeak *= 0.35;   // mas suave que la fisica lejos del agujero (si no, las estrellas se estiran en circulos por todo el cielo)
        float ang = 0.5 * (aWeak + aStrong + sqrt((aWeak - aStrong) * (aWeak - aStrong) + 0.09));
        ang *= 1.0 - smoothstep(1.26, 2.8, ql);   // 4.3: x1.4 con el tamano del agujero
        float3 axW = cross(dir, B);
        float sa = length(axW);
        if (sa > 1e-5) bent = normalize(EndRot(dir, axW / sa, ang));
    }
    return emis * AR_BH_BRIGHT;
}

// 4.5: banda de polvo del disco que pasa por delante (blanca junto al agujero, naranja y polvosa a los lados, se
// ensancha hacia los lados) + resplandor alrededor del aro. Se mide en angulos del cielo, no en la tangente: asi
// la banda sigue gruesa hasta el horizonte. a = cuanto tapa lo de atras.
float3 BHBand(float3 dir, out float a)
{
    float3 B = AR_END_BH_DIR;
    float3 X, Y;
    EndBasis(B, X, Y);
    float cr = cos(AR_BH_ROLL), sr = sin(AR_BH_ROLL);   // 4.6: el mismo giro que el disco de BHTrace
    float3 Xr = X * cr - Y * sr, Yr = X * sr + Y * cr;
    float fb = dot(dir, B);
    float s = atan2(dot(dir, Xr), fb);         // a lo largo de la banda (0 = agujero)
    float u = abs(s);
    float v = asin(clamp(dot(dir, Yr), -1.0, 1.0)) - 0.025;   // un poco arriba: junto a la franja del disco real
    float w = AR_BH_BAND_W0 + AR_BH_BAND_W1 * u * u;
    float g = exp(-(v * v) / (w * w));
    float t = g_view.time;
    float n1 = PFbm(float2(s * 16.0 - t * 0.004, v / w * 1.3), 5);     // vetas a lo largo
    float n2 = PFbm(float2(s * 4.0 + 7.0, v / w * 0.5 + 3.0), 4);      // nubes de polvo grandes
    float dust = saturate((n1 - 0.25) * 1.6) * (0.45 + 1.1 * n2 * n2);
    float fade = 1.0 - smoothstep(1.0, 1.3, u);   // se apaga antes del horizonte: asi no tapa los planetas de abajo
    float I = AR_BH_BAND * exp(-u * 1.7) * fade;
    float3 col = lerp(float3(1.0, 0.96, 0.90), float3(0.92, 0.52, 0.24), smoothstep(0.12, 0.85, u));
    col *= lerp(0.55, 1.05, n2);
    a = saturate(g * (0.25 + 0.75 * dust) * fade);
    float3 c = col * (g * (0.25 + dust) * I);
    // resplandor: blanco por fuera del aro, gris azulado dentro de la sombra (como en la referencia)
    float x = acos(clamp(fb, -1.0, 1.0)) / atan(AR_END_BH_RS);
    float3 halo = x > 1.0 ? float3(1.0, 0.94, 0.86) * exp(-(x - 1.0) * 2.0)
                          : float3(0.30, 0.34, 0.45) * (0.25 + 0.75 * x * x * x * x);
    return c + halo * AR_BH_HALO;
}

// ------------------------------------------------------------------ estrellas
float3 EndStarLayer(float3 d, float K, float dens, float sharp, float bright)
{
    float3 g = d * K;
    float3 cell = floor(g);
    float h = BHHash3(cell);
    if (h > dens) return float3(0.0, 0.0, 0.0);
    float3 o = float3(BHHash3(cell + float3(17.0, 3.0, 5.0)), BHHash3(cell + float3(7.0, 29.0, 11.0)), BHHash3(cell + float3(13.0, 5.0, 31.0))) * 0.2 + 0.4;   // lejos del borde de la celda (sin estrellas cortadas)
    float3 dv = (g - cell) - o;
    float s = exp(-dot(dv, dv) * sharp);
    float u = h / dens;
    float mag = u * u * u * u;                       // pocas estrellas muy brillantes
    float tc = BHHash3(cell + float3(41.0, 43.0, 47.0));
    float3 tint = tc < 0.25 ? float3(0.62, 0.74, 1.0) : (tc < 0.60 ? float3(0.95, 0.96, 1.0) : (tc < 0.85 ? float3(1.0, 0.88, 0.68) : float3(1.0, 0.66, 0.42)));
    return tint * (s * bright * (0.12 + 2.4 * mag));
}

float3 EndStars(float3 d)
{
    float3 c = EndStarLayer(d, 110.0, 0.10, 50.0, 1.6);
    c += EndStarLayer(d, 230.0, 0.06, 36.0, 0.8);
    c += EndStarLayer(d, 470.0, 0.03, 30.0, 0.35);
    return c;
}

// ------------------------------------------------------------------ nebulosa
float3 EndNebula(float3 dir)
{
    float t = g_view.time * 0.012;
    float3 p = dir * 2.2;
    float wq = EndFbm3(p * 0.8 + float3(t, -t * 0.7, t * 0.3), 3);
    float3 pw = p + float3(wq, -wq, wq * 0.5) * 1.6;
    float big = smoothstep(0.30, 0.72, EndFbm3(dir * 0.9 + float3(4.0, 1.0, 7.0), 3));   // donde hay gas y donde no
    float n1 = EndFbm3(pw + float3(3.1, 0.0, 0.0), 6);
    float n2 = EndFbm3(pw * 1.3 + float3(8.7, 2.0, 1.0), 4);
    float fil = 1.0 - abs(2.0 * EndFbm3(pw * 1.9 + float3(4.4, 4.4, 4.4), 4) - 1.0);   // filamentos
    float dust = EndFbm3(pw * 2.6 + float3(1.0, 7.0, 3.0), 4);
    float h = t * 0.35;
    float3 cA = lerp(float3(0.10, 0.32, 0.45), float3(0.12, 0.40, 0.30), 0.5 + 0.5 * sin(h));
    float3 cB = lerp(float3(0.42, 0.14, 0.32), float3(0.25, 0.12, 0.45), 0.5 + 0.5 * sin(h * 1.3 + 2.0));
    float3 cC = lerp(float3(0.50, 0.26, 0.10), float3(0.45, 0.12, 0.10), 0.5 + 0.5 * sin(h * 0.8 + 4.0));
    float g1 = saturate(n1 * 1.5 - 0.35);
    float g2 = saturate(n2 * 1.5 - 0.45);
    float3 c = cA * (g1 * g1 * g1) * 1.6 + cB * (g2 * g2) * 1.0 + cC * (fil * fil * fil * fil) * g1 * 1.2;
    c *= 1.0 - 0.8 * smoothstep(0.50, 0.68, dust);   // nubes de polvo oscuro
    return c * big * 0.45;
}

// ------------------------------------------------------------------ galaxia
// lejana, quieta en el cielo; solo gira sobre su eje (como un spinner)
float3 EndGalaxy(float3 dir)
{
    float3 G = normalize(float3(-0.707, 0.45, -0.707));
    float f = dot(dir, G);
    if (f < 0.40) return float3(0.0, 0.0, 0.0);
    float3 X, Y;
    EndBasis(G, X, Y);
    float2 q = float2(dot(dir, X), dot(dir, Y)) / f;
    float ca = cos(0.6), sa = sin(0.6);
    q = float2(q.x * ca - q.y * sa, q.x * sa + q.y * ca);
    q.y /= 0.42;
    float2 gq = q / 0.78;
    float rr = length(gq);
    if (rr > 1.7) return float3(0.0, 0.0, 0.0);
    float spn = g_view.time * 0.04;
    float cs = cos(spn), sn = sin(spn);
    float2 qr = float2(gq.x * cs + gq.y * sn, -gq.x * sn + gq.y * cs);
    // brazos con bordes irregulares (coordenadas movidas con ruido)
    float2 wv = float2(PFbm(qr * 3.0 + 1.3, 4), PFbm(qr * 3.0 + 7.9, 4)) - 0.5;
    float2 qw = qr + wv * 0.12;
    float rw = length(qw);
    float aw = atan2(qw.y, qw.x);
    float spiral = 2.0 * aw - log(rw + 0.03) * 4.2;
    float armA = 0.5 + 0.5 * cos(spiral);
    float arms = armA * armA * armA;
    float clouds = PFbm(qr * 9.0 + 2.0, 6);
    float fine = PFbm(qr * 32.0 - 4.0, 4);
    // polvo oscuro en el borde de adentro de cada brazo
    float laneA = 0.5 + 0.5 * cos(spiral - 0.9);
    float lane = pow(laneA, 6.0) * smoothstep(0.06, 0.30, rw) * (0.5 + 0.7 * PFbm(qr * 14.0 + 9.0, 4));
    float diskI = exp(-rw * 3.0) * (0.12 + 1.5 * arms * (0.4 + 0.9 * clouds) + 0.35 * sqrt(armA) * fine);
    // nucleo + barra
    float2 bq = float2(qr.x, qr.y * 2.6);
    float bulge = exp(-rr * rr * 30.0) * 2.0 + exp(-rr * 7.0) * 0.40 + exp(-dot(bq, bq) * 30.0) * 0.45;
    // cumulos de estrellas jovenes (azul-blanco) a lo largo de los brazos
    float knot = smoothstep(0.70, 0.88, PFbm(qr * 26.0 + 5.0, 3)) * arms * smoothstep(0.10, 0.30, rw) * exp(-rw * 2.5) * 0.7;
    // (sin estrellas propias: las celdas en el plano inclinado salian como rayitas; ya hay estrellas en todo el cielo)
    float3 young = float3(0.55, 0.70, 1.0), old = float3(1.0, 0.82, 0.58);
    float3 c = young * (diskI * (0.6 + 0.6 * arms)) + old * (bulge + diskI * 0.35)
             + float3(0.78, 0.88, 1.0) * (knot * 1.3);
    c *= 1.0 - 0.75 * saturate(lane);
    c += old * (exp(-rr * 1.8) * 0.04);
    return c * (0.55 * saturate(1.7 - rr));
}

// ------------------------------------------------------------------ planetas
// Planetas reales y famosos (tipo):
// 0 Jupiter  1 Saturno  2 Tierra  3 Marte  4 gigante de hielo (Neptuno/Urano)  5 Venus
// 6 55 Cancri e (lava)  7 TrES-2b (el mas oscuro)  8 HD 189733b (azul cobalto)  9 luna rocosa
void MoonColors(int idx, out float3 a, out float3 b)
{
    if (idx == 0) { a = float3(0.85, 0.75, 0.35); b = float3(0.95, 0.88, 0.55); }        // Io (azufre)
    else if (idx == 1) { a = float3(0.80, 0.76, 0.68); b = float3(0.95, 0.93, 0.88); }   // Europa (hielo)
    else if (idx == 2) { a = float3(0.45, 0.42, 0.38); b = float3(0.70, 0.66, 0.60); }   // Ganimedes
    else if (idx == 3) { a = float3(0.25, 0.23, 0.22); b = float3(0.45, 0.42, 0.40); }   // Calisto
    else if (idx == 4) { a = float3(0.75, 0.50, 0.20); b = float3(0.90, 0.68, 0.35); }   // Titan (neblina naranja)
    else if (idx == 5) { a = float3(0.70, 0.66, 0.68); b = float3(0.90, 0.85, 0.85); }   // Triton
    else if (idx == 6) { a = float3(0.45, 0.35, 0.30); b = float3(0.60, 0.50, 0.42); }   // Fobos / Deimos
    else { a = float3(0.50, 0.50, 0.50); b = float3(0.78, 0.78, 0.76); }                 // Luna
}

void EndPlanetData(int i, out float3 C0, out float rad, out int type, out float3 colA, out float3 colB,
                   out float ringR, out float tilt, out int ringStyle, out float seed, out int moons, out int moonSet)
{
    colA = float3(0.0, 0.0, 0.0); colB = colA; ringR = 0.0; tilt = 1.0; ringStyle = 0; moons = 0; moonSet = 0;
    if (i == 0)      { C0 = float3( 0.00, -0.30, -0.954); rad = 0.064; type = 0; seed = 21.0; moons = 4; moonSet = 0; }     // Jupiter + Io, Europa, Ganimedes, Calisto
    else if (i == 1) { C0 = float3(-0.41, -0.77, -0.49); rad = 0.060; type = 1; seed = 23.0; ringR = 2.3; tilt = 0.30; moons = 2; moonSet = 4; }   // Saturno + Titan
    else if (i == 2) { C0 = float3(-0.033, 0.999, 0.012); rad = 0.026; type = 1; seed = 1.0;  ringR = 7.0; tilt = 0.42; ringStyle = 2; }   // J1407b (anillos gigantes)
    else if (i == 3) { C0 = float3( 0.60, -0.77, -0.22); rad = 0.034; type = 4; seed = 3.0;  colA = float3(0.10, 0.22, 0.75); colB = float3(0.30, 0.50, 0.95); moons = 1; moonSet = 5; }   // Neptuno + Triton
    else if (i == 4) { C0 = float3(-0.77, -0.57,  0.28); rad = 0.024; type = 3; seed = 5.0;  moons = 2; moonSet = 6; }   // Marte + Fobos, Deimos
    else if (i == 5) { C0 = float3(-0.331, -0.225, -0.916); rad = 0.044; type = 2; seed = 7.0;  moons = 1; moonSet = 7; }   // Tierra + Luna
    else if (i == 6) { C0 = float3( 0.33, -0.26,  0.91); rad = 0.024; type = 7; seed = 9.0; }   // TrES-2b
    else if (i == 7) { C0 = float3( 0.643, -0.669, -0.372); rad = 0.040; type = 4; seed = 11.0; colA = float3(0.45, 0.78, 0.82); colB = float3(0.65, 0.90, 0.92); ringR = 1.9; tilt = 0.65; ringStyle = 1; }   // Urano
    else if (i == 8) { C0 = float3(-0.456, -0.407, 0.792); rad = 0.034; type = 5; seed = 13.0; }   // Venus
    else if (i == 9) { C0 = float3(-0.92, -0.358, -0.161); rad = 0.026; type = 6; seed = 15.0; }   // 55 Cancri e
    else             { C0 = float3( 0.48, -0.26, -0.84); rad = 0.036; type = 8; seed = 17.0; colA = float3(0.06, 0.18, 0.62); colB = float3(0.15, 0.35, 0.85); }   // HD 189733b
}

// Color de la superficie. P = punto del planeta en sus propias coordenadas (gira con el), A = eje, lat = seno de la latitud
float3 EndSurface(int type, float3 P, float3 A, float lat, float seed, float3 colA, float3 colB, float ndl,
                  out float3 glow, out float specMask)
{
    glow = float3(0.0, 0.0, 0.0);
    specMask = 0.0;
    float t = g_view.time;
    float3 sv = float3(seed, seed * 0.37, seed * 0.71);
    if (type == 0 || type == 1)
    {
        // gigantes de gas: bandas con bordes turbulentos y remolinos
        float3 Ps = P + A * (lat * 5.0);                                  // estirado a lo largo de las bandas
        float turb = EndFbm3(Ps * 2.6 + sv, 6);
        float fine = EndFbm3(Ps * 8.0 - sv, 4);
        float b = lat * (type == 0 ? 16.0 : 14.0) + (turb - 0.5) * 2.2 + (fine - 0.5) * 0.5;
        float3 cream = type == 0 ? float3(0.95, 0.90, 0.80) : float3(0.93, 0.86, 0.66);
        float3 tanC  = type == 0 ? float3(0.86, 0.62, 0.40) : float3(0.84, 0.72, 0.50);
        float3 brown = type == 0 ? float3(0.55, 0.32, 0.20) : float3(0.70, 0.58, 0.40);
        // franjas claras (zonas) y oscuras (cinturones) con borde marcado
        float belt = smoothstep(-0.35, 0.35, sin(b));
        float3 c = lerp(cream, tanC, belt);
        float dk = saturate(0.5 + 0.5 * sin(b * 0.5 + 1.3));
        c = lerp(c, brown, belt * dk * dk * (type == 0 ? 0.9 : 0.35));
        c *= 0.86 + 0.28 * fine;
        if (type == 0)
        {
            // Gran Mancha Roja y ovalos blancos
            float3 E1 = normalize(cross(A, float3(0.3, 0.1, 0.95)));
            float3 E2 = cross(A, E1);
            float sl = -0.36;
            float3 S0 = normalize((E1 * 0.8 + E2 * 0.6) * sqrt(1.0 - sl * sl) + A * sl);
            float3 dS = P - S0;
            float2 sp = float2(dot(dS, normalize(cross(A, S0))), dot(dS, A)) / float2(0.24, 0.13);
            float sr = length(sp);
            float sw = EndFbm3(float3(atan2(sp.y, sp.x) * 1.5 + sr * 5.0, sr * 6.0, seed), 4);
            float spot = 1.0 - smoothstep(0.75, 1.0, sr);
            float3 spotC = lerp(float3(0.72, 0.30, 0.18), float3(0.92, 0.58, 0.38), sw) * (0.85 + 0.25 * smoothstep(0.2, 0.9, sr));
            c = lerp(c, spotC, spot * (dot(P, S0) > 0.0 ? 1.0 : 0.0));
            float ov = smoothstep(0.76, 0.92, BHNoise3(Ps * 6.0 + sv * 2.0)) * smoothstep(0.15, 0.45, abs(lat)) * (1.0 - belt);
            c = lerp(c, float3(0.97, 0.95, 0.92), ov * 0.6);
        }
        else
        {
            c = lerp(c, float3(0.72, 0.74, 0.70), smoothstep(0.80, 0.95, abs(lat)) * 0.5);   // polos azulados de Saturno
        }
        return c;
    }
    if (type == 2)
    {
        // Tierra: oceanos, continentes con montanas, desiertos, selvas, hielo y nubes que giran
        float cont = EndFbm3(P * 1.5 + sv, 7);
        float ridge = 1.0 - abs(2.0 * EndFbm3(P * 4.5 + sv * 2.0, 5) - 1.0);
        float landV = cont + 0.04 * (ridge - 0.5);
        float isLand = smoothstep(0.505, 0.52, landV);
        float shallow = smoothstep(0.42, 0.505, landV);
        float moist = EndFbm3(P * 3.0 - sv, 4);
        float al = abs(lat);
        float3 ocean = lerp(float3(0.008, 0.035, 0.12), float3(0.03, 0.16, 0.30), shallow * shallow);
        float3 green = lerp(float3(0.05, 0.15, 0.05), float3(0.20, 0.30, 0.11), moist);
        float dry = smoothstep(0.42, 0.30, moist) * (1.0 - smoothstep(0.30, 0.55, al)) * smoothstep(0.08, 0.20, al);
        float3 ground = lerp(green, float3(0.72, 0.57, 0.36), dry);
        ground = lerp(ground, float3(0.40, 0.36, 0.30), smoothstep(0.65, 0.90, ridge * smoothstep(0.54, 0.64, landV)));   // montanas
        ground = lerp(ground, float3(0.33, 0.34, 0.24), smoothstep(0.62, 0.78, al));   // tundra
        float3 c = lerp(ocean, ground, isLand);
        float ice = smoothstep(0.84, 0.90, al + (moist - 0.5) * 0.12);
        c = lerp(c, float3(0.90, 0.93, 0.97), ice);
        // nubes (giran un poco mas rapido que el planeta) con remolinos
        float3 Pc = EndRot(P, A, t * 0.004);
        // nubes finas y alargadas por el viento (antes manchas grandes)
        float3 Pcs = Pc + A * (dot(Pc, A) * 1.5);
        float cl = EndFbm3(Pcs * 3.0 + sv * 3.0 + float3(0.0, 0.0, t * 0.002), 7);
        float clB = 1.0 - abs(2.0 * EndFbm3(Pcs * 9.0 - sv, 4) - 1.0);
        float cloud = smoothstep(0.54, 0.74, cl + (clB - 0.5) * 0.22) * (0.65 + 0.35 * smoothstep(0.1, 0.4, al));
        c = lerp(c, float3(0.96, 0.96, 0.97), cloud * 0.92);
        specMask = (1.0 - isLand) * (1.0 - cloud) * (1.0 - ice);
        // luces de ciudades en el lado de noche
        float cityN = BHNoise3(P * 140.0 + sv) * BHNoise3(P * 37.0 - sv);
        float city = smoothstep(0.45, 0.70, cityN) * isLand * (1.0 - dry) * (1.0 - ice) * (1.0 - cloud * 0.85);
        glow = float3(1.0, 0.68, 0.32) * (city * saturate(-ndl * 4.0 + 0.2) * 0.55);
        return c;
    }
    if (type == 3)
    {
        // Marte: rojo oxido, zonas oscuras, un gran canon, volcanes, crateres y casquetes
        float n = EndFbm3(P * 2.2 + sv, 7);
        float3 c = lerp(float3(0.36, 0.16, 0.09), float3(0.80, 0.42, 0.22), smoothstep(0.38, 0.62, n));
        c *= 0.85 + 0.3 * EndFbm3(P * 12.0, 4);
        float3 Nc = normalize(A * 0.15 + cross(A, float3(0.2, 0.9, 0.3)));
        float canyon = (1.0 - smoothstep(0.012, 0.035, abs(dot(P, Nc)) + (EndFbm3(P * 9.0, 3) - 0.5) * 0.03)) * smoothstep(0.1, 0.5, dot(P, cross(Nc, A)));
        c *= 1.0 - 0.55 * canyon;
        float2 vr = EndVoronoi3(P * 9.0 + sv);
        c *= 0.92 + 0.10 * smoothstep(0.15, 0.30, vr.x) - 0.10 * (1.0 - smoothstep(0.05, 0.20, vr.x));
        c = lerp(c, float3(0.95, 0.93, 0.90), smoothstep(0.88, 0.93, abs(lat) + (n - 0.5) * 0.08));
        return c;
    }
    if (type == 4 || type == 8)
    {
        // gigantes de hielo / HD 189733b: color profundo, bandas suaves y nubes alargadas por el viento
        float3 Ps = P + A * (lat * 6.0);
        float b = EndFbm3(Ps * 1.8 + sv, 5);
        float3 c = lerp(colA, colB, saturate(b * 0.9 + lat * 0.25 * sin(lat * 9.0)));
        float streak = EndFbm3(EndRot(Ps, A, t * 0.01) * 4.0 + sv * 2.0, 5);
        c = lerp(c, float3(0.92, 0.96, 1.0), smoothstep(0.62, 0.80, streak) * (type == 8 ? 0.55 : 0.35));
        if (type == 4 && colA.b > 0.7)
        {
            // Neptuno: gran mancha oscura
            float3 E1 = normalize(cross(A, float3(0.9, 0.2, 0.3)));
            float3 S0 = normalize(E1 * 0.95 - A * 0.30);
            float3 dS = P - S0;
            float2 sp = float2(dot(dS, normalize(cross(A, S0))), dot(dS, A)) / float2(0.22, 0.12);
            c = lerp(c, colA * 0.35, (1.0 - smoothstep(0.7, 1.0, length(sp))) * (dot(P, S0) > 0.0 ? 1.0 : 0.0));
        }
        if (type == 4 && colA.b <= 0.7) c = lerp(c, colB * 1.08, smoothstep(0.6, 0.95, lat) * 0.4);   // Urano: polo mas claro
        return c;
    }
    if (type == 5)
    {
        // Venus: nubes amarillentas en forma de V
        float3 Ps = P + A * (lat * 3.0);
        float n = EndFbm3(EndRot(Ps, A, abs(lat) * 1.6) * 2.4 + sv, 7);
        return lerp(float3(0.80, 0.64, 0.38), float3(0.98, 0.90, 0.68), n);
    }
    if (type == 6)
    {
        // 55 Cancri e: placas de corteza oscura partidas, lava que brilla en las grietas y lagos de lava
        // celdas torcidas con ruido (si no, parecia cascaron de huevo); grietas finas, unas calientes y otras ya frias
        float3 wv = float3(EndFbm3(P * 3.0 + sv, 3), EndFbm3(P * 3.0 + sv + 5.0, 3), EndFbm3(P * 3.0 + sv + 9.0, 3)) - 0.5;
        float2 vr = EndVoronoi3(P * 4.0 + sv + wv * 1.4);
        float n = EndFbm3(P * 6.0 + sv, 5);
        float crack = 1.0 - smoothstep(0.0, 0.025 + 0.05 * n, vr.y - vr.x);
        crack *= smoothstep(0.38, 0.60, EndFbm3(P * 5.0 - sv, 3));
        float lake = smoothstep(0.60, 0.68, EndFbm3(P * 1.8 - sv + wv, 5));
        float lava = saturate(crack * (0.5 + 0.6 * n) + lake);
        float fl = 0.85 + 0.15 * sin(t * 0.8 + n * 12.0);
        glow = lerp(float3(1.0, 0.22, 0.03), float3(1.0, 0.70, 0.28), lava * lava) * (lava * 1.5 * fl);
        return lerp(float3(0.05, 0.045, 0.045), float3(0.16, 0.11, 0.09), n) * (1.0 - lava);
    }
    if (type == 7)
    {
        // TrES-2b: casi negro (refleja menos del 1 % de la luz), brillo rojizo tenue
        float n = EndFbm3((P + A * lat * 4.0) * 2.0 + sv, 5);
        glow = float3(0.06, 0.012, 0.008) * (0.6 + 0.4 * n) * (0.4 + 0.6 * saturate(ndl + 0.3));
        return float3(0.018, 0.016, 0.02) * (0.8 + 0.4 * n);
    }
    // luna rocosa: mares oscuros y crateres con borde claro
    float n = EndFbm3(P * 2.5 + sv, 6);
    float3 c = lerp(colA, colB, smoothstep(0.35, 0.65, n));
    float2 v1 = EndVoronoi3(P * 5.0 + sv);
    float2 v2 = EndVoronoi3(P * 14.0 - sv);
    float cr = (1.0 - smoothstep(0.18, 0.30, v1.x)) * 0.25 - smoothstep(0.26, 0.32, v1.x) * (1.0 - smoothstep(0.32, 0.40, v1.x)) * 0.25;
    cr += (1.0 - smoothstep(0.15, 0.26, v2.x)) * 0.15 - smoothstep(0.22, 0.27, v2.x) * (1.0 - smoothstep(0.27, 0.33, v2.x)) * 0.12;
    return c * (1.0 - cr) * (0.85 + 0.25 * EndFbm3(P * 20.0, 3));
}

// anillos: color y densidad segun la distancia (u = 0 borde de adentro, 1 de afuera)
float4 EndRingColor(float u, int style, float seed)
{
    float fineB = PFbm(float2(u * 70.0, 0.5 + seed), 4);
    float fine2 = PFbm(float2(u * 260.0, 3.5 + seed), 3);
    float dens;
    float3 col;
    if (style == 0)
    {
        dens = 0.45 + 0.40 * fineB + 0.25 * (fine2 - 0.5);
        dens *= 1.0 - (1.0 - smoothstep(0.0, 0.022, abs(u - 0.64))) * 0.94;   // division de Cassini
        dens *= 1.0 - (1.0 - smoothstep(0.0, 0.006, abs(u - 0.90))) * 0.80;   // division de Encke
        dens *= lerp(0.30, 1.0, smoothstep(0.0, 0.32, u));                     // anillo C (tenue)
        col = lerp(float3(0.70, 0.62, 0.50), float3(0.96, 0.89, 0.76), fineB);
        col = lerp(col, float3(0.80, 0.74, 0.66), smoothstep(0.66, 0.75, u) * 0.5);
    }
    else if (style == 1)
    {
        dens = 0.0;
        for (int k = 0; k < 5; k++) dens += exp(-pow((u - (0.18 + float(k) * 0.18)) * 110.0, 2.0)) * (k == 4 ? 1.4 : 0.8);
        col = float3(0.55, 0.60, 0.65);
    }
    else
    {
        dens = (0.35 + 0.65 * fineB) * (0.6 + 0.4 * sin(u * 70.0 + seed)) * (0.8 + 0.4 * fine2);
        dens *= 1.0 - (1.0 - smoothstep(0.0, 0.03, abs(u - 0.45))) * 0.95;   // hueco que abrio una luna
        dens *= 1.0 - (1.0 - smoothstep(0.0, 0.02, abs(u - 0.72))) * 0.9;
        col = lerp(float3(0.85, 0.55, 0.35), float3(0.95, 0.85, 0.70), u);
    }
    return float4(col, saturate(dens * (style == 1 ? 0.6 : 0.85)));
}

// planeta (+ anillo + lunas) sobre el fondo c
float3 EndPlanetSystem(float3 dir, float3 c, float3 C, float rad, int type, float3 colA, float3 colB,
                       float ringR, float tilt, int ringStyle, float seed, int moons, int moonSet)
{
    float3 B = AR_END_BH_DIR;
    float3 X, Y;
    EndBasis(C, X, Y);
    float f = dot(dir, C);
    float2 q = float2(dot(dir, X), dot(dir, Y)) / f / rad;   // en radios del planeta
    float t = g_view.time;
    float ct = sqrt(max(1.0 - tilt * tilt, 0.0));
    float3 Nr = normalize(Y * ct - C * tilt);                // plano de los anillos
    float3 A = ringR > 0.0 ? Nr : normalize(Y + X * 0.18 - C * 0.12);   // eje de giro

    // cual esfera se ve aqui (planeta o una luna): la mas cercana
    float bestD = 1e9;
    int best = -1;
    float2 bq = float2(0.0, 0.0);
    float bz = 0.0;
    float r2p = dot(q, q);
    if (r2p < 1.0) { best = 0; bz = sqrt(1.0 - r2p); bestD = -bz; bq = q; }
    for (int i = 0; i < moons; i++)
    {
        float ma = t * (0.05 + 0.03 * float(i)) + seed * 2.0 + float(i) * 2.1;
        float mr = 2.2 + float(i);
        float2 mc = float2(cos(ma), sin(ma) * 0.30) * mr;
        float rk = 0.17 - 0.02 * float(i);
        float2 qs = (q - mc) / rk;
        float r2 = dot(qs, qs);
        if (r2 < 1.0)
        {
            float z = sqrt(1.0 - r2);
            float dd = sin(ma) * mr - z * rk;
            if (dd < bestD) { bestD = dd; best = i + 1; bz = z; bq = qs; }
        }
    }

    // anillo: donde lo cruza este rayo
    float ringS = 1e9;
    float4 ring = float4(0.0, 0.0, 0.0, 0.0);
    if (ringR > 0.0)
    {
        float s = q.y * ct / tilt;
        float3 Pr = X * q.x + Y * q.y + C * s;
        float rr = length(Pr) / ringR;
        float inner = ringStyle == 2 ? 0.18 : 0.60;
        if (rr > inner && rr < 1.0)
        {
            ring = EndRingColor((rr - inner) / (1.0 - inner), ringStyle, seed);
            // sombra del planeta sobre el anillo
            float bb = dot(Pr, B);
            float dPerp = sqrt(max(dot(Pr, Pr) - bb * bb, 0.0));
            float shadowP = bb < 0.0 ? 1.0 - smoothstep(0.97, 1.03, dPerp) : 0.0;
            float lightR = 0.35 + 0.65 * abs(dot(Nr, B));
            ring.rgb *= 0.42 * lightR * (1.0 - 0.92 * shadowP);
            ringS = s;
        }
    }

    float3 res = c;
    // halo de atmosfera alrededor del planeta
    if (best <= 0 && r2p < 1.35 && type != 7 && type != 9)   // tambien bajo el borde del planeta (si no, quedaba una raya oscura)
    {
        float3 nE = normalize(X * q.x + Y * q.y);
        float hl = saturate(dot(nE, B) * 0.7 + 0.3);
        float g = pow(saturate(1.0 - (sqrt(r2p) - 1.0) / 0.12), 2.4) * hl;
        float3 atmH = type == 2 ? float3(0.35, 0.60, 1.0) : (type == 3 ? float3(0.9, 0.55, 0.40) : (type == 6 ? float3(1.0, 0.40, 0.12) : lerp(colB, float3(0.9, 0.92, 0.95), 0.5)));
        if (type == 0 || type == 1) atmH = float3(0.85, 0.75, 0.60);
        res = lerp(res, atmH * 0.5, g * (type == 2 ? 0.45 : 0.30));
    }
    if (ring.a > 0.0 && (best < 0 || ringS > bestD)) res = lerp(res, ring.rgb, ring.a);   // anillo por detras
    if (best >= 0)
    {
        int ty = type;
        float3 cA = colA, cB = colB;
        float sd = seed;
        if (best > 0) { ty = 9; MoonColors(moonSet + best - 1, cA, cB); sd = seed + float(best) * 5.0; }
        float3 n = normalize(X * bq.x + Y * bq.y - C * bz);
        float ndl = dot(n, B);
        float spin = best == 0 ? 0.02 + 0.02 * frac(seed * 0.71) : 0.03;
        float3 P = EndRot(n, A, -t * spin);
        float lat = dot(P, A);
        float3 glow;
        float specMask;
        float3 alb = EndSurface(ty, P, A, lat, sd, cA, cB, ndl, glow, specMask);
        // sombra de los anillos sobre el planeta
        float ringShade = 1.0;
        if (best == 0 && ringR > 0.0)
        {
            float dn = dot(B, Nr);
            float u = abs(dn) > 1e-3 ? -dot(n, Nr) / dn : -1.0;
            if (u > 0.0)
            {
                float rr = length(n + B * u) / ringR;
                float inner = ringStyle == 2 ? 0.18 : 0.60;
                if (rr > inner && rr < 1.0) ringShade = 1.0 - 0.85 * EndRingColor((rr - inner) / (1.0 - inner), ringStyle, seed).a;
            }
        }
        bool gas = ty == 0 || ty == 1 || ty == 4 || ty == 5 || ty == 8;
        float wrap = gas ? 0.12 : 0.02;
        float diff = saturate((ndl + wrap) / (1.0 + wrap));
        float limb = pow(max(bz, 0.0), gas ? 0.45 : 0.20);
        float3 pc = alb * (diff * 0.62 * limb * ringShade + 0.006) + glow;
        if (specMask > 0.0) pc += float3(1.0, 0.95, 0.85) * (pow(saturate(dot(n, normalize(B - C))), 70.0) * 0.30 * specMask * saturate(ndl * 4.0));
        float3 atm = ty == 2 ? float3(0.35, 0.60, 1.0) : (ty == 3 ? float3(0.9, 0.55, 0.40) : (ty == 9 || ty == 7 ? float3(0.0, 0.0, 0.0) : lerp(cB, float3(0.9, 0.95, 1.0), 0.5)));
        float rim = 1.0 - bz;
        pc += atm * (rim * rim * rim * saturate(ndl + 0.25) * (ty == 2 ? 0.45 : 0.20));
        float edge = 1.0 - smoothstep(0.97, 1.0, 1.0 - bz * bz);
        res = lerp(res, pc, edge);
    }
    if (ring.a > 0.0 && best >= 0 && ringS <= bestD) res = lerp(res, ring.rgb, ring.a);   // anillo por delante
    return res;
}

float3 EndPlanets(float3 dir, float3 c)
{
    float t = g_view.time;
    AR_LOOP for (int i = 0; i < 11; i++)
    {
        float3 C0, colA, colB;
        float rad, ringR, tilt, seed;
        int type, ringStyle, moons, moonSet;
        EndPlanetData(i, C0, rad, type, colA, colB, ringR, tilt, ringStyle, seed, moons, moonSet);
        // dan la vuelta despacio a tu alrededor (eje vertical)
        float orb = t * 0.004 * (0.6 + frac(seed * 0.37));
        float co = cos(orb), so = sin(orb);
        float3 Up = float3(0.0, 1.0, 0.0);
        float3 C = normalize(C0 * co + cross(Up, C0) * so + Up * (dot(Up, C0) * (1.0 - co)));
        float fd = dot(dir, C);
        if (fd < 0.80) continue;
        // 4.4: cerca del planeta (y sus anillos o lunas) se promedian 4 muestras por pixel: bordes y detalles sin dientes
        float ext = rad * 1.25 * max(max(ringR, moons > 0 ? 3.4 + float(moons) : 0.0), 1.5);
        float3 dq = dir / fd - C;
        if (dot(dq, dq) > ext * ext)
        {
            c = EndPlanetSystem(dir, c, C, rad * 1.25, type, colA, colB, ringR, tilt, ringStyle, seed, moons, moonSet);
            continue;
        }
        float3 PX, PY;
        EndBasis(C, PX, PY);
        float3 acc = float3(0.0, 0.0, 0.0);
        AR_LOOP for (int k = 0; k < 4; k++)
        {
            float2 o = k == 0 ? float2(0.125, 0.375) : (k == 1 ? float2(-0.375, 0.125) : (k == 2 ? float2(0.375, -0.125) : float2(-0.125, -0.375)));
            acc += EndPlanetSystem(normalize(dir + (PX * o.x + PY * o.y) * AR_END_PIXEL), c, C, rad * 1.25, type, colA, colB, ringR, tilt, ringStyle, seed, moons, moonSet);
        }
        c = acc * 0.25;
    }
    return c;
}

// ------------------------------------------------------------------ todo junto
float3 EndBackground(float3 dir)
{
    float3 c = EndStars(dir) + EndNebula(dir);   // 4.3: sin galaxia (pedido)
    return EndPlanets(dir, c);
}

float3 EndSky(float3 dir)
{
    float T;
    float3 bent;
    float3 c = BHTrace(dir, T, bent);
    if (T > 0.003) c += EndBackground(bent) * T;
    float ba;
    float3 band = BHBand(dir, ba);   // 4.5: por delante de todo
    return band + c * (1.0 - ba);
}

// version barata (reflejos y luz rebotada): solo el brillo general y el resplandor del agujero
float3 EndSkyLite(float3 dir)
{
    float f = saturate(dot(dir, AR_END_BH_DIR));
    float f2 = f * f;
    float f8 = f2 * f2 * f2 * f2;
    return float3(0.010, 0.010, 0.016) + float3(1.0, 0.62, 0.30) * (f8 * f8 * 0.6);
}
