// ============================================================================
// objectsterrain.fx - 地形融合物体（悬崖等，固定非半透明 AlphaTest，0 骨骼）
// ============================================================================

#define FORBID_FACTION_COLOR
#define SPECIAL_SAS_HEADER

#include "PBRobj.fxh"

int _SasGlobal : SasGlobal
<
    int3 SasVersion = int3(1, 0, 0);
    string UIWidget = "None";
    int MaxSupportedInstancingMode = 1;
    int MaxLocalLights = 8;
    string RenderBin = "TerrainLikeGroundObject";
> = 0;

#ifndef _3DSMAX_

// 注：TerrainLikeGroundObject 固定使用 0 骨骼（World 矩阵）；
// 若日后遇到直接输入世界坐标的模型，可在此文件本地重写专属 VS 替换 VS_H_Unified(0)。
technique Default
{
    pass p0
    {
        VertexShader     = compile vs_3_0 VS_H_Unified(0);
        PixelShader      = compile ps_3_0 PS_H_UNIFIED();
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
        VertexShader     = compile vs_3_0 VS_M_Unified(0);
        PixelShader      = compile ps_3_0 PS_M_UNIFIED();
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
        VertexShader     = compile vs_2_0 VS_ShadowMaker_Unified(0);
        PixelShader      = compile ps_2_0 PS_ShadowMaker_NoAlphaTest();
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 1;
        CullMode         = D3DCULL_CW;
        AlphaBlendEnable = 0;
        AlphaTestEnable  = 0;
    }
}

#endif // _3DSMAX_
