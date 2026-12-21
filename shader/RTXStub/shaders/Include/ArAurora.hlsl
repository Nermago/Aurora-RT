// 3.7: aurora boreal (biomas de nieve, de noche). Archivo aparte para verla en el visor (aurora_lab\end_viewer, /aurora)
// Necesita Fbm() de Renderer.hlsl. 3 cortinas grandes y verticales: cada una es una "sabana" que cuelga del cielo sobre una
// linea ondulada; se calcula donde cruza el rayo de vista la sabana (sin capas: sin rayas). Verde abajo, rosa / violeta /
// rojo arriba, orilla rosada abajo, rayos verticales que se mueven. AR_AURORA_K = brillo.
#ifndef AR_LOOP
#define AR_LOOP [loop]
#endif
#define AR_AURORA_K   0.50
#define AR_AURORA_H0  1.0     // altura de la orilla de abajo (unidades del dibujo)
#define AR_AURORA_S   1.5     // 4.2: tamano: 1 = como antes (~300 bloques), 1.5 = 2/3 (~200 bloques)
#define AR_AURORA_H1  (AR_AURORA_H0 + 2.2 / AR_AURORA_S)   // altura de arriba

float ArAuroraLine(float u, float fb, float t)
{
    float s = u * AR_AURORA_S;
    return (fb - 1.0) * 4.5 + 0.6 + (1.3 * sin(s * 0.32 + t * 0.05 + fb * 2.1)
         + 2.2 * (Fbm(float2(s * 0.22 + t * 0.02, fb * 7.3)) - 0.5)) / AR_AURORA_S;
}

float3 ArAurora(float3 dir)
{
    if (dir.y <= 0.0) return float3(0, 0, 0);
    float t = g_view.time;
    float2 k = dir.xz / max(dir.y, 0.02);   // por cada unidad de altura, cuanto avanza el rayo en el suelo
    float3 sum = float3(0, 0, 0);
    AR_LOOP for (int b = 0; b < 3; b++)
    {
        float fb = float(b);
        float ang = fb * 1.05 + 0.35;
        float2 ax = float2(cos(ang), sin(ang));
        float ku = dot(k, ax);
        float kv = dot(k, float2(-ax.y, ax.x));
        // altura H donde el rayo cruza la cortina: H*kv = linea(H*ku) (3 pasos suaves)
        float kvs = kv >= 0.0 ? max(kv, 1e-3) : min(kv, -1e-3);
        float H = 0.5 * (AR_AURORA_H0 + AR_AURORA_H1);
        AR_LOOP for (int it = 0; it < 4; it++)
        {
            float Hn = ArAuroraLine(H * ku, fb, t) / kvs;
            H = lerp(H, clamp(Hn, -4.0, 8.0), 0.65);
        }
        float u = H * ku;
        float miss = abs(H * kv - ArAuroraLine(u, fb, t)) * AR_AURORA_S;          // 0 = el rayo si toca la cortina
        float hit = exp(-miss * miss * 2.0);
        float hn = (H - AR_AURORA_H0) / (AR_AURORA_H1 - AR_AURORA_H0);   // 0 abajo .. 1 arriba
        float vert = smoothstep(-0.06, 0.04, hn) * pow(saturate(1.0 - hn), 1.1) * (1.0 + 1.5 * exp(-hn * hn * 40.0));
        float rn = Fbm(float2(u * AR_AURORA_S * 7.0 + t * 0.30, fb * 3.1));
        float rays = 0.15 + 2.4 * rn * rn;
        float pulse = 0.75 + 0.25 * sin(t * 0.45 + fb * 1.7 + u * AR_AURORA_S * 0.6);
        float graze = sqrt(clamp(length(k) / max(abs(kv), 1e-3), 1.0, 3.0));   // vista de lado: se ve mas gruesa
        float far = exp(-max(H, 0.0) * length(k) * 0.06) * smoothstep(0.15, 0.6, abs(kv) / max(length(k), 1e-3));   // lejos o de punta: se apaga (sin ruido)
        float3 top = b == 0 ? float3(0.95, 0.12, 0.55) : (b == 1 ? float3(0.55, 0.15, 1.0) : float3(1.0, 0.18, 0.12));
        float3 low = b == 1 ? float3(0.05, 0.95, 0.70) : float3(0.08, 1.0, 0.30);
        float3 c = lerp(low, top, smoothstep(0.25, 0.80, hn));
        c = lerp(float3(1.0, 0.30, 0.65), c, smoothstep(0.0, 0.06, hn));   // orilla rosada abajo
        sum += c * (hit * vert * rays * pulse * graze * far);
        // resplandor suave alrededor de la cortina
        float Hm = 0.5 * (AR_AURORA_H0 + AR_AURORA_H1);
        float wg = (Hm * kv - ArAuroraLine(Hm * ku, fb, t)) * AR_AURORA_S / 1.5;
        sum += low * (0.025 * exp(-wg * wg) * exp(-Hm * length(k) * 0.03));
    }
    return sum * AR_AURORA_K * smoothstep(0.0, 0.10, dir.y);
}
