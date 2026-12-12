// ============================================================================
// buildingsgeneric.fx - 中立/通用建筑（禁用阵营色、动态云反射、损伤破洞焦黑与烧红）
// ============================================================================

#define FORBID_FACTION_COLOR
#define DYNAMIC_CLOUD_REF

#define FORBID_CLIPPING_CONSTANT
const bool AlphaTestEnable =1 ;
const bool CullingEnable = 1 ;
const bool DepthWriteEnable = 1 ;

#ifndef _3DSMAX_

#define CUSTOM_PS_MATERIAL_HOOK
#define CUSTOM_SHADOW_ALPHA_HOOK

texture DamagedTexture
<
    string UIWidget = "None";
>;
sampler2D DamagedTextureSampler
<string Texture = "DamagedTexture";> = sampler_state {
    Texture   = < DamagedTexture >;
    MinFilter = 2;
    MagFilter = 2;
    MipFilter = 2;
    AddressU  = Wrap;
    AddressV  = Wrap;
};

void ModifyMaterialPS(
    float4 mainTexUV, float vAlpha, float3 worldPE, float2 vPos, inout float3 N, float3 V, float time, float3 realHC,
    inout float3 baseColor, inout float sm, inout float metalness,
    inout float3 extra_glow, inout float3 extra_cavity, inout float extra_alpha)
{
    float4 dmgtex = tex2D(DamagedTextureSampler, mainTexUV.zw);
    dmgtex        = (vAlpha < 0.375) ? dmgtex : 1.0;
    extra_alpha  *= dmgtex.a;
    baseColor    *= dmgtex.rgb;
    sm           *= dmgtex.r * dmgtex.g * dmgtex.b;
    extra_glow.r += (dmgtex.a < 0.375) ? 0.0 : saturate(0.8 - dmgtex.a);
}

void ModifyShadowAlphaPS(float4 mainTexUV, float vAlpha, inout float extra_alpha)
{
    float dmgalpha = tex2D(DamagedTextureSampler, mainTexUV.zw).a;
    dmgalpha       = (vAlpha < 0.375) ? dmgalpha : 1.0;
    extra_alpha   *= dmgalpha;
}

#define CUSTOM_PS_M_HOOK

void ModifyMaterialPS_M(
    float4 mainTexUV, float vAlpha, float3 realHC,
    inout float3 baseColor, inout float3 extra_glow, inout float extra_alpha)
{
    float4 dmgtex = tex2D(DamagedTextureSampler, mainTexUV.zw);
    dmgtex        = (vAlpha < 0.375) ? dmgtex : 1.0;
    baseColor    *= dmgtex.rgb;
    extra_alpha  *= dmgtex.a;
}

#endif // _3DSMAX_

#define CUSTOM_STYLE_CONST_HOOK

void ModifyStyleConstPS(
    inout float minRoughness, inout float kDiffuse, inout float kSpecular,
    inout float kAmbient, inout float kSkybox, inout float kExtraHC, inout float kFresnel, inout float emissiveMultiplier)
{
    minRoughness = 0.25; // spm.r = 1 时的最低感官粗糙度，防止除零
    kDiffuse     = 1.0;  // 直接光漫反射基准乘子
    kSpecular    = 0.25; // 直接光高光基准乘子
    kAmbient     = 0.5;  // 环境漫反射补光乘子
    kSkybox      = 0.8;  // 天空盒环境镜面反射乘子
    kExtraHC     = 0.0;  // 阵营色额外自发光亮度
    kFresnel     = 0.2;  // 标准电介质白色 F0 补偿系数
    emissiveMultiplier = 0.0; // 自发光总乘子；写负数时自动反转读取 1 - spm.a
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
            AlphaTestEnable  = 1;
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
