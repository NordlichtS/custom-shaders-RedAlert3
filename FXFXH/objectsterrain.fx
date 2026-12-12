// ============================================================================
// objectsterrain.fx - 地形融合物体（悬崖/岩石等，独立于通用物件管线，仅引用 COMMON.FXH）
//   - 0 骨骼刚体网格（无骨骼蒙皮分支）
//   - 高/中画质光照模型与 TERRAIN.FX 对齐（MacroSampler 扰动、无 AO、F0=specmap）
//   - 固定非半透明 AlphaTest 渲染，RenderBin = "TerrainLikeGroundObject"
// ============================================================================

 #define VERTEX_ACCENT_LIGHT // 开启：环境漫反射叠加 VS 预累积的 AccentLight；默认关闭与 TERRAIN.FX 一致

#define SPECIAL_SAS_HEADER
#include "COMMON.FXH"

int _SasGlobal : SasGlobal
<
    int3 SasVersion = int3(1, 0, 0);
    string UIWidget = "None";
    int MaxSupportedInstancingMode = 1;
    int MaxLocalLights = 8;
    string RenderBin = "TerrainLikeGroundObject";
> = 0;


// ============================================================================
// 地形物件专属参数与贴图采样器
// ============================================================================

float2 MapCellSize
<
    string UIWidget = "None";
    string SasBindAddress = "Terrain.Map.CellSize";
> = float2(10.0, 10.0);

texture MacroSampler
<
    string UIWidget = "None";
    string SasBindAddress = "Terrain.MacroTexture";
>;
sampler2D MacroSamplerSampler
<string Texture = "MacroSampler";> = sampler_state {
    Texture   = < MacroSampler >;
    MinFilter = 2;
    MagFilter = 2;
    MipFilter = 2;
    AddressU  = Wrap;
    AddressV  = Wrap;
};

texture DiffuseTexture
<
    string UIName = "(BASE)DiffuseTexture";
    string ResourceMapType = "Normal";
    string TextureColorSpace = "Linear";
>;
sampler2D DiffuseTextureSampler
<string Texture = "DiffuseTexture";> = sampler_state {
    Texture       = < DiffuseTexture >;
    MinFilter     = 2;
    MagFilter     = 2;
    MipFilter     = 2;
    MaxAnisotropy = 4;
    AddressU      = Wrap;
    AddressV      = Wrap;
};

texture NormalMap SEMANTIC_3DSMAX(NormalMap)
<
    string UIName = "(NRM)NormalMap";
    string ResourceMapType = "Normal";
    string TextureColorSpace = "Linear";
>;
sampler2D NormalMapSampler
<string Texture = "NormalMap";> = sampler_state {
    Texture   = < NormalMap >;
    MinFilter = 2;
    MagFilter = 2;
    MipFilter = 2;
    AddressU  = Wrap;
    AddressV  = Wrap;
};

texture SpecMap
<
    string UIName = "(SPM)SpecMap";
    string ResourceMapType = "Normal";
    string TextureColorSpace = "Linear";
>;
sampler2D SpecMapSampler
<string Texture = "SpecMap";> = sampler_state {
    Texture       = < SpecMap >;
    MinFilter     = 2;
    MagFilter     = 2;
    MipFilter     = 2;
    MaxAnisotropy = 4;
    AddressU      = Wrap;
    AddressV      = Wrap;
};


#ifndef _3DSMAX_
// ============================================================================
// 高画质管线 (vs_3_0 / ps_3_0)
// ============================================================================

struct VS_H_input
{
    float4 position : POSITION0;
    float4 normal   : NORMAL0;
    float4 tangent  : TANGENT0;
    float4 binormal : BINORMAL0;
    float4 texcoord : TEXCOORD0;
    float4 color    : COLOR;
};

struct VS_H_output
{
    float4 Position    : POSITION;
    float4 VertexColor : COLOR0;    // RGB: 可选 AccentLight; A: 顶点 Alpha * OpacityOverride
    float2 TexCoord    : TEXCOORD0;
    float4 ShadowCS    : TEXCOORD1;
    float4 FogCloudUV  : TEXCOORD2; // XY: 战争迷雾 UV; ZW: 云影 UV
    float3 WorldPE     : TEXCOORD3; // WorldP - EyePos
    float3 WorldN      : TEXCOORD4;
    float3 WorldT      : TEXCOORD5;
    float3 WorldB      : TEXCOORD6;
};

VS_H_output VS_H(VS_H_input i)
{
    VS_H_output o;

    float3 WorldP    = mul(float4(i.position.xyz, 1.0), World);
    float4 WorldPos4 = float4(WorldP, 1.0);

    o.WorldN = normalize(mul(i.normal.xyz,   (float3x3)World));
    o.WorldT = mul(i.tangent.xyz,  (float3x3)World);
    o.WorldB = mul(i.binormal.xyz, (float3x3)World);

    o.WorldPE       = WorldP - getEYEpos();
    o.ShadowCS      = mul(WorldPos4, ShadowMapWorldToShadow);
    o.FogCloudUV.xy = getWarfogUV(WorldPos4);
    o.FogCloudUV.zw = getCloudUV(WorldPos4);
    o.TexCoord      = i.texcoord.xy;

#ifdef VERTEX_ACCENT_LIGHT
    o.VertexColor.rgb = getAccentLight(o.WorldN);
#else
    o.VertexColor.rgb = 0.0;
#endif
    o.VertexColor.a = i.color.a * OpacityOverride;

    o.Position = mul(WorldPos4, getVPmatrix());
    return o;
}

float4 PS_H(VS_H_output i) : COLOR
{
    // 风格化光照常数（与 TERRAIN.FX 对齐）
    const float MinRoughness_Dark   = 0.3;
    const float MinRoughness_Bright = 0.1;
    const float BumpScale           = 1.5;
    const float K_diffuse           = 1.0;
    const float K_specular          = 1.2;
    const float K_ambient           = 1.0;
    const float K_envSpec           = 0.8;
    const float K_pointLight        = 1.5;

    float3 WorldP = i.WorldPE + getEYEpos();

    float4 dif     = tex2D(DiffuseTextureSampler, i.TexCoord);
    float4 nrm     = tex2D(NormalMapSampler,      i.TexCoord);
    float  specmap = tex2D(SpecMapSampler,        i.TexCoord).r;

    float2 macroUV    = WorldP.xy / (MapCellSize.xy * 64.0);
    float3 macroColor = tex2D(MacroSamplerSampler, macroUV).rgb;

    float3 baseColor = dif.rgb * macroColor;
    baseColor       *= baseColor; // Gamma 2.0 -> 线性空间
    float  opacity   = saturate(dif.a * i.VertexColor.a);

    // ------------------------------------------------------------------------
    // 1. 世界空间法线（沿用 W3D 物体切线空间约定）、视线与反射向量
    // ------------------------------------------------------------------------
    float3 vertexN = normalize(i.WorldN);
    float2 nrmXY   = (nrm.xy * 2.0 - 1.0) * (-BumpScale);
    float3 N       = normalize(vertexN + nrmXY.x * i.WorldB + nrmXY.y * i.WorldT);
    float3 V       = normalize(-i.WorldPE);
    float3 R       = reflect(-V, N);

    // ------------------------------------------------------------------------
    // 2. 风格化粗糙度（由 macroColor 扰动最低粗糙度）与高光参数
    // ------------------------------------------------------------------------
    float  macroLuma           = dot(macroColor, macroColor);
    float  minRoughness        = lerp(MinRoughness_Dark, MinRoughness_Bright, macroLuma);
    float  perceptualRoughness = lerp(1.0, minRoughness, specmap);
    float  linearRoughness     = perceptualRoughness * perceptualRoughness;
    float  specOOA             = 1.0 / linearRoughness; // specmap=0 时等于 1.0，实现严格 90 度截断

    float  specPeak    = (specmap * specmap) * K_specular; // 峰值 = specmap^2，不受粗糙度影响
    float  directF0    = specmap;                          // 无色调，直射光 F0 = specmap
    float3 diffuseTerm = baseColor * K_diffuse;

    // ------------------------------------------------------------------------
    // 3. 环境光漫反射（无 AO）+ 环境光镜面反射（仅受 AmbientLightColor，F0=0）
    // ------------------------------------------------------------------------
    float3 irradi_color = AmbientLightColor;
#ifdef VERTEX_ACCENT_LIGHT
    irradi_color += i.VertexColor.rgb * 0.25 ;
#endif
    irradi_color *= K_ambient;

    float omNV       = 1.0 - saturate(dot(V, N));
    float omNV2      = omNV * omNV;
    float envFresnel = omNV2 * omNV2; // saturate(dotVN) 四次方掠射增量

    float3 ambientALL = irradi_color * baseColor
                      + AmbientLightColor * ((specmap * specmap) * envFresnel * K_envSpec);

    // ------------------------------------------------------------------------
    // 4. 阳光直射光：内联三线性 PCF 阴影 + 云影 + dot(V, sunDir) Fresnel + 抛物线高光
    // ------------------------------------------------------------------------
    float3 sunDir   = getSUNdir();
    float3 sunColor = getSUNcolor();
    float  sunTilt  = dot(N, sunDir);
    float  sunMask  = (sunTilt > 0.0) ? 1.0 : 0.0;

    if (HasShadow)
    {
        float3 ShadowMapUV  = i.ShadowCS.xyz / i.ShadowCS.w;
        float4 SM4          = Shadowmap_Zero_Zero_OneOverMapSize_OneOverMapSize;
        float2 fractionalUV = frac(ShadowMapUV.xy / SM4.w);

        float4 samples;
        samples.x = tex2Dlod(ShadowMapSampler, float4(ShadowMapUV.xy,          0.0, 0.0)).x;
        samples.y = tex2Dlod(ShadowMapSampler, float4(ShadowMapUV.xy + SM4.yz, 0.0, 0.0)).x;
        samples.z = tex2Dlod(ShadowMapSampler, float4(ShadowMapUV.xy + SM4.zx, 0.0, 0.0)).x;
        samples.w = tex2Dlod(ShadowMapSampler, float4(ShadowMapUV.xy + SM4.zw, 0.0, 0.0)).x;

        float4 sunlightquad = saturate((samples - ShadowMapUV.z) * 255 + 0.5);
        float2 bLR = lerp(sunlightquad.xy, sunlightquad.zw, fractionalUV.x);
        float  bUD = lerp(bLR.x, bLR.y, fractionalUV.y);
        sunColor *= bUD;
    }

    float3 cloudColor = tex2D(CloudTextureSampler, i.FogCloudUV.zw).rgb;
    sunColor *= cloudColor * cloudColor;

    float sin2Theta_sun = 0.5 - 0.5 * dot(V, sunDir);
    float f_sun         = sin2Theta_sun * sin2Theta_sun;
    float fresnel_sun   = lerp(directF0, 1.0, f_sun);

    float sunLobe = saturate(dot(R, sunDir) * specOOA - specOOA + 1.0);
    float sunSpec = (sunLobe * sunLobe) * specPeak * fresnel_sun;

    float3 sunALL = (diffuseTerm * saturate(sunTilt) + sunSpec) * (sunColor * sunMask);

    // ------------------------------------------------------------------------
    // 5. 点光源循环：半径空间归一化 + 独立基于 dot(V, PLL) 的 Fresnel
    // ------------------------------------------------------------------------
    float3 PLdiffLight = 0.0;
    float3 PLspecLight = 0.0;

    for (int itpl = 0; itpl < min(8, NumPointLights); itpl++)
    {
        float3 PLpos      = PointLight[itpl].Position - WorldP;
        float3 PLcolor    = PointLight[itpl].Color;
        float  PLrangeMAX = PointLight[itpl].Range_Inner_Outer.y;

        if (PLrangeMAX < 1.0) { continue; }
        float3 PLrelative = PLpos / PLrangeMAX;
        float  PLdist     = length(PLrelative);
        if (PLdist > 1.0) { continue; }

        float3 PLL    = PLrelative / PLdist;
        float  PLtilt = dot(PLL, N);
        if (PLtilt <= 0.0) { continue; }

        //float sin2Theta_pl = 0.5 - 0.5 * dot(V, PLL);
        //float f_pl         = sin2Theta_pl * sin2Theta_pl;
        //float fresnel_pl   = lerp(directF0, 1.0, f_pl);

        float  plLobe  = saturate(dot(R, PLL) * specOOA - specOOA + 1.0);
        float  plRem   = 1.0 - PLdist;
        float  decay   = (plRem * plRem) * (plRem * (1.0 + 3.0 * PLdist));
        float3 plAtten = PLcolor * decay;

        PLdiffLight += plAtten * PLtilt;
        PLspecLight += plAtten * (plLobe * plLobe) ;// * fresnel_pl;
    }

    float3 PLtotal = (PLdiffLight * diffuseTerm + PLspecLight * specPeak) * K_pointLight;

    // ------------------------------------------------------------------------
    // 6. 战争迷雾（仅遮蔽环境光与阳光，不影响点光源）、整体染色与输出
    // ------------------------------------------------------------------------
    float3 shroudColor = tex2D(ShroudTextureSampler, i.FogCloudUV.xy).rgb;
    float3 OUTCOLOR    = ((ambientALL + sunALL) * shroudColor + PLtotal) * TintColor;

    OUTCOLOR = clamp(OUTCOLOR, 0.0, 64.0);
    return float4(OUTCOLOR, opacity);
}


// ============================================================================
// 中画质精简管线 (Default_M，vs_3_0 / ps_3_0)
//   - 独立简化 VS：0 骨骼变换 + 顶点采样战争迷雾并预乘顶点色与 TintColor
//   - PS：sRGB 空间，MacroSampler + ddx/ddy 面法线 Lambert + 内联三线性 PCF 阴影
// ============================================================================

struct VS_M_input
{
    float4 position : POSITION0;
    float4 texcoord : TEXCOORD0;
    float4 color    : COLOR;
};

struct VS_M_output
{
    float4 Position    : POSITION;
    float4 VertexColor : COLOR0;    // RGB: i.color.rgb * shroudColor * TintColor; A: i.color.a * OpacityOverride
    float2 TexCoord    : TEXCOORD0;
    float4 ShadowCS    : TEXCOORD1;
    float3 WorldPE     : TEXCOORD2;
};

VS_M_output VS_M(VS_M_input i)
{
    VS_M_output o;

    float3 WorldP    = mul(float4(i.position.xyz, 1.0), World);
    float4 WorldPos4 = float4(WorldP, 1.0);

    float2 fogUV       = getWarfogUV(WorldPos4);
    float3 shroudColor = tex2Dlod(ShroudTextureSampler, float4(fogUV, 0.0, 0.0)).rgb;

    o.VertexColor = float4(i.color.rgb * shroudColor * TintColor, i.color.a * OpacityOverride);
    o.TexCoord    = i.texcoord.xy;
    o.ShadowCS    = mul(WorldPos4, ShadowMapWorldToShadow);
    o.WorldPE     = WorldP - getEYEpos();
    o.Position    = mul(WorldPos4, getVPmatrix());
    return o;
}

float4 PS_M(VS_M_output i) : COLOR
{
    float4 dif = tex2D(DiffuseTextureSampler, i.TexCoord);

    float3 WorldP     = i.WorldPE + getEYEpos();
    float2 macroUV    = WorldP.xy / (MapCellSize.xy * 64.0);
    float3 macroColor = tex2D(MacroSamplerSampler, macroUV).rgb;
    float3 baseColor  = dif.rgb * macroColor; // 全程 sRGB 空间，不做平方转换

    // 通过屏幕空间导数重构几何面法线并朝向相机翻转
    float3 flatN = normalize(cross(ddx(i.WorldPE), ddy(i.WorldPE)));
    flatN        = (dot(flatN, -i.WorldPE) < 0.0) ? -flatN : flatN;

    float3 sunColor   = getSUNcolor();
    float  sunLambert = saturate(dot(flatN, getSUNdir()));

    if (HasShadow)
    {
        float3 ShadowMapUV  = i.ShadowCS.xyz / i.ShadowCS.w;
        float4 SM4          = Shadowmap_Zero_Zero_OneOverMapSize_OneOverMapSize;
        float2 fractionalUV = frac(ShadowMapUV.xy / SM4.w);

        float4 samples;
        samples.x = tex2Dlod(ShadowMapSampler, float4(ShadowMapUV.xy,          0.0, 0.0)).x;
        samples.y = tex2Dlod(ShadowMapSampler, float4(ShadowMapUV.xy + SM4.yz, 0.0, 0.0)).x;
        samples.z = tex2Dlod(ShadowMapSampler, float4(ShadowMapUV.xy + SM4.zx, 0.0, 0.0)).x;
        samples.w = tex2Dlod(ShadowMapSampler, float4(ShadowMapUV.xy + SM4.zw, 0.0, 0.0)).x;

        float4 sunlightquad = saturate((samples - ShadowMapUV.z) * 255.0 + 0.5);
        float2 bLR = lerp(sunlightquad.xy, sunlightquad.zw, fractionalUV.x);
        float  bUD = lerp(bLR.x, bLR.y, fractionalUV.y);
        sunColor *= bUD;
    }

    float3 OUTCOLOR = baseColor * (AmbientLightColor + sunColor * sunLambert) * i.VertexColor.rgb;
    OUTCOLOR = clamp(OUTCOLOR, 0.0, 64.0);
    return float4(OUTCOLOR, saturate(dif.a * i.VertexColor.a));
}


// ============================================================================
// 阴影图管线 (_CreateShadowMap，vs_2_0 / ps_2_0)
// ============================================================================

struct VSOutput_CreateShadowMap
{
    float4 Position  : POSITION;
    float4 ClipSpace : TEXCOORD0;
};

VSOutput_CreateShadowMap VS_CreateShadowMap(float4 position : POSITION0)
{
    VSOutput_CreateShadowMap o;

    float3 WorldP = mul(float4(position.xyz, 1.0), World);
    o.Position    = mul(float4(WorldP, 1.0), getVPmatrix());
    o.ClipSpace   = o.Position;
    return o;
}

float4 PS_CreateShadowMap(VSOutput_CreateShadowMap i) : COLOR
{
    return (i.ClipSpace.z / i.ClipSpace.w);
}


// ============================================================================
// Techniques
// ============================================================================

technique Default
{
    pass p0
    {
        VertexShader     = compile vs_3_0 VS_H();
        PixelShader      = compile ps_3_0 PS_H();
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 1;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 0;
        AlphaTestEnable  = 1;
        AlphaFunc        = D3DCMP_GREATEREQUAL;
        AlphaRef         = 96;
    }
}

technique Default_M
{
    pass p0
    {
        VertexShader     = compile vs_3_0 VS_M();
        PixelShader      = compile ps_3_0 PS_M();
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 1;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 0;
        AlphaTestEnable  = 1;
        AlphaFunc        = D3DCMP_GREATEREQUAL;
        AlphaRef         = 96;
    }
}

technique _CreateShadowMap
{
    pass p0
    {
        VertexShader     = compile vs_2_0 VS_CreateShadowMap();
        PixelShader      = compile ps_2_0 PS_CreateShadowMap();
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 1;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 0;
        AlphaTestEnable  = 0;
    }
}

#endif // _3DSMAX_
