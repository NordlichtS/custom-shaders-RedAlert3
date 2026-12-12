// ============================================================================
// objectsPBR.fx - 通用 PBR 变种（开启 ENV_CUSTOM 预过滤天空盒与全局风格常数可调）
// ============================================================================
//#define _3DSMAX_
/*

fxc.exe /O2 /T fx_2_0 /Fo   objectsPBR.fxo   objectsPBR.FX

fxc.exe /T fx_2_0 /Fo   objectsPBR.fxo   objectsPBR.FX  


*/




#define REAL_PBR_TEXTURE
#define ENV_CUSTOM
#define CUSTOM_PS_MATERIAL_HOOK

void ModifyMaterialPS(
    float4 mainTexUV, float vAlpha, float3 worldPE, float2 vPos, inout float3 N, float3 V, float time, float3 realHC,
    inout float3 baseColor, inout float sm, inout float metalness,
    inout float3 extra_glow, inout float3 extra_cavity, inout float extra_alpha)
{
    extra_alpha *= vAlpha;
}

#ifndef _3DSMAX_

#define CUSTOM_SHADOW_ALPHA_HOOK

void ModifyShadowAlphaPS(float4 mainTexUV, float vAlpha, inout float extra_alpha)
{
    extra_alpha *= vAlpha;
}

#define CUSTOM_PS_M_HOOK

void ModifyMaterialPS_M(
    float4 mainTexUV, float vAlpha, float3 realHC,
    inout float3 baseColor, inout float3 extra_glow, inout float extra_alpha)
{
    extra_alpha *= vAlpha;
}

#endif // _3DSMAX_

// 全局风格化光照常数可调面板（通过 CUSTOM_STYLE_CONST_HOOK 注入 PS_H_UNIFIED）
float MinRoughness
<   string UIName = "MinRoughness"; float UIMin = 0.05; float UIMax = 0.50; float UIStep = 0.01;
> = 0.12;
// spm.r = 1 时的最低感官粗糙度（下限防止 1/r^4 溢出，同时保留清晰反射与天空盒 Mip 层次）

float K_diffuse
<   string UIName = "K_diffuse"; float UIMin = 0.0; float UIMax = 2.0; float UIStep = 0.05;
> = 1.0;
// 直接光漫反射乘子（业界标准 Lambert 基准为 1.0）

float K_specular
<   string UIName = "K_specular"; float UIMin = 0.0; float UIMax = 1.0; float UIStep = 0.01;
> = 0.25;
// 直接光高光基础乘子（拟合 Cook-Torrance 相对 Lambert 约 1/4 的参考基准比例）

float K_ambient
<   string UIName = "K_ambient"; float UIMin = 0.0; float UIMax = 2.0; float UIStep = 0.05;
> = 0.5;
// 环境漫反射乘子（均衡 AccentLight + AmbientLight 暗部补光）

float K_skybox
<   string UIName = "K_skybox"; float UIMin = 0.0; float UIMax = 2.0; float UIStep = 0.05;
> = 0.8;
// 天空盒环境镜面反射整体乘子（略留老引擎 LDR/Bloom 压暗余量）

float K_extraHC
<   string UIName = "K_extraHC"; float UIMin = 0.0; float UIMax = 2.0; float UIStep = 0.05;
> = 0.2;
// 阵营色额外自发光亮度

float K_fresnel
<   string UIName = "K_fresnel"; float UIMin = 0.0; float UIMax = 0.5; float UIStep = 0.01;
> = 0.16;
// 非金属随光滑度叠加的白色 F0 补偿系数 (f0Boost = K_fresnel * sm，0.04 标准电介质 F0)

float EmissiveMultiplier
<   string UIName = "EmissiveMultiplier(glow)"; float UIMin = -9.0; float UIMax = 9.0; float UIStep = 0.1;
> = 0.0;
// 自发光总乘子；写负数时自动反转读取 1 - spm.a

#define CUSTOM_STYLE_CONST_HOOK

void ModifyStyleConstPS(
    inout float minRoughness, inout float kDiffuse, inout float kSpecular,
    inout float kAmbient, inout float kSkybox, inout float kExtraHC, inout float kFresnel, inout float emissiveMultiplier)
{
    minRoughness       = MinRoughness;
    kDiffuse           = K_diffuse;
    kSpecular          = K_specular;
    kAmbient           = K_ambient;
    kSkybox            = K_skybox;
    kExtraHC           = K_extraHC;
    kFresnel           = K_fresnel;
    emissiveMultiplier = EmissiveMultiplier;
}

#define SPECIAL_SAS_HEADER
#include "PBRobj.fxh"

int _SasGlobal : SasGlobal
<
    int3 SasVersion = int3(1, 0, 0);
    string UIWidget = "None";
    int MaxSupportedInstancingMode = 1;
    int MaxLocalLights = 8;
> = 0;

#ifndef _3DSMAX_

int VSchooserExpr()
{
    return clamp(NumJointsPerVertex, 0, 1);
}

VertexShader VS_H_Array[2] = {
    compile vs_3_0 VS_H_Unified(0),
    compile vs_3_0 VS_H_Unified(1),
};

VertexShader VS_M_Array[2] = {
    compile vs_3_0 VS_M_Unified(0),
    compile vs_3_0 VS_M_Unified(1),
};

VertexShader VS_Shadow_Array[2] = {
    compile vs_2_0 VS_ShadowMaker_Unified(0),
    compile vs_2_0 VS_ShadowMaker_Unified(1),
};

int SMPSchooserExpr()
{
    return (AlphaTestEnable) ? 1 : 0;
}

PixelShader PS_Shadow_Array[2] = {
    compile ps_2_0 PS_ShadowMaker_NoAlphaTest(),
    compile ps_2_0 PS_ShadowMaker_AlphaTest(),
};

technique Default
{
    pass p0
    <string ExpressionEvaluator = "Objects";>
    {
        VertexShader     = VS_H_Array[ VSchooserExpr() ];
        PixelShader      = compile ps_3_0 PS_H_UNIFIED();
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 1;
        CullMode         = D3DCULL_CW;
        SrcBlend         = D3DBLEND_SRCALPHA;
        DestBlend        = D3DBLEND_INVSRCALPHA;
        AlphaFunc        = D3DCMP_GREATEREQUAL;
        AlphaRef         = 96;
    }
}

technique Default_M
{
    pass p0
    <string ExpressionEvaluator = "Objects";>
    {
        VertexShader     = VS_M_Array[ VSchooserExpr() ];
        PixelShader      = compile ps_3_0 PS_M_UNIFIED();
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 1;
        CullMode         = D3DCULL_CW;
        SrcBlend         = D3DBLEND_SRCALPHA;
        DestBlend        = D3DBLEND_INVSRCALPHA;
        AlphaFunc        = D3DCMP_GREATEREQUAL;
        AlphaRef         = 96;
    }
}

technique _CreateShadowMap
{
    pass p0
    {
        VertexShader     = VS_Shadow_Array[ VSchooserExpr() ];
        PixelShader      = PS_Shadow_Array[ SMPSchooserExpr() ];
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 1;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 0;
        AlphaTestEnable  = 0;
    }
}

#endif // _3DSMAX_
