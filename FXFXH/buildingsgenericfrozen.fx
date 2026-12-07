// ============================================================================
// buildingsgenericfrozen.fx - 中立/通用冰冻建筑（禁用阵营色、损伤破洞焦黑 + 单 Pass 冰霜覆层）
// ============================================================================

#define FORBID_FACTION_COLOR
#define DYNAMIC_CLOUD_REF
#define CUSTOM_PS_MATERIAL_HOOK

#ifndef _3DSMAX_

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

void ModifyShadowAlphaPS(float4 mainTexUV, float vAlpha, inout float extra_alpha)
{
    float dmgalpha = tex2D(DamagedTextureSampler, mainTexUV.zw).a;
    dmgalpha       = (vAlpha < 0.375) ? dmgalpha : 1.0;
    extra_alpha   *= dmgalpha;
}

#define CUSTOM_PS_M_HOOK

void ModifyMaterialPS_M(
    float4 mainTexUV, float vAlpha,
    inout float3 baseColor, inout float3 extra_glow, inout float extra_alpha)
{
    float4 dmgtex = tex2D(DamagedTextureSampler, mainTexUV.zw);
    dmgtex        = (vAlpha < 0.375) ? dmgtex : 1.0;
    baseColor    *= dmgtex.rgb;
    extra_alpha  *= dmgtex.a;
    baseColor     = lerp(baseColor, float3(0.25, 0.55, 0.95), 0.55);
    extra_glow    = 0.0;
}

#endif // _3DSMAX_

void ModifyMaterialPS(
    float4 mainTexUV, float vAlpha, float3 worldPE, float2 vPos, inout float3 N, float3 V, float time,
    inout float3 baseColor, inout float sm, inout float metalness,
    inout float3 extra_glow, inout float3 extra_cavity, inout float extra_alpha)
{
#ifndef _3DSMAX_
    float4 dmgtex = tex2D(DamagedTextureSampler, mainTexUV.zw);
    dmgtex        = (vAlpha < 0.375) ? dmgtex : 1.0;
    extra_alpha  *= dmgtex.a;
    baseColor    *= dmgtex.rgb;
#endif
    // 用 DDX / DDY 计算几何平面法线，并按 dot(flatN, V) 保证始终朝向相机一侧
    float3 flatN  = normalize(cross(ddx(worldPE), ddy(worldPE)));
    float  flatNV = dot(flatN, V);
    flatN         = (flatNV < 0.0) ? -flatN : flatN;
    flatNV        = abs(flatNV);

    // 2x2 查表 Dither：直接把 4 个像素的阈值放在 [0, 1] 的 flatNV 范围内（对应约 0.5~0.75 掠射过渡区，无需拉伸范围）
    // 2x2 Bayer 空间排布：(0,0)=.x, (1,0)=.y, (0,1)=.z, (1,1)=.w
    const float4 ditherThresh = float4(0.71875, 0.59375, 0.53125, 0.65625);
    float2 p2        = step(0.25, frac(vPos * 0.5));
    int    ditherIdx = (int)(p2.x + p2.y * 2.0);
    N                = (flatNV < ditherThresh[ditherIdx]) ? flatN : N;

    // 取消一切自发光；随主法线 (1 - dot(V, N)) 菲涅尔项强化染蓝；感官粗糙度与金属度均设为 0.25 压暗漫反射
    float fresnelVN = 1.0 - saturate(dot(V, N));
    baseColor       = lerp(baseColor, float3(0.12, 0.45, 0.95), saturate(0.20 + 0.80 * fresnelVN));
    sm              = 0.852; // 对应 perceptualRoughness = lerp(1.0, 0.12, 0.852) ≈ 0.25
    metalness       = 0.25;
    extra_glow      = 0.0;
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
