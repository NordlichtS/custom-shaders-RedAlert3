// ============================================================================
// PBRobj.fxh
// 整合版高画质 Objects & Buildings PBR 核心依赖头文件：
//   - 引用架构：仅引用 COMMON.FXH，并在本文件内自包含全部所需 VS（全四元数骨骼旋转、双骨骼软绑定禁用切线空间）与阴影 PS
//   - 扩展架构：所有外层特效（履带滚动、建筑损伤、光照图、纳米建造、磁暴、铁幕、冰冻）与游戏内 technique 均下放至外层小 .fx 文件；
//               本文件仅保留核心算法、3 个外层扩展钩子，以及 3ds Max 预览用 technique MAXPREV
//   - 环境反射分支：通过 #define ENV_CUSTOM 严格二选一
//       * 开启 ENV_CUSTOM ：Corona Mod 预过滤天空盒 Cubemap (cmft mipCount=9, glossScale=17, glossBias=3)
//       * 关闭 ENV_CUSTOM ：ARPBR 程序化地平线上下半球（开启 DYNAMIC_CLOUD_REF 时叠加 ExactDome 动态云反射）
//   - 环境漫反射：统一采用 VS 预累积的 VertexColor AccentLight + AmbientLightColor
//   - 阳光与点光源高光：统一共用简化抛物线高光；阳光独立 Fresnel，环境与点光源共用 Fresnel Mask
//   - Alpha 与裁剪：主 PS 不做提前 clip，所有启用的 Alpha 相乘后统一输出至 OUTCOLOR.a 交由外层小 .fx 的 RenderState 控制；浮点阴影图保留按需 clip
// ============================================================================

// 核心编译开关（外层 .fx 文件在 #include 本文件前按需定义）：
// #define ENV_CUSTOM              // 开启：使用 Corona Mod 预过滤天空盒；关闭：使用 ARPBR 程序化地平线（可配 DYNAMIC_CLOUD_REF）
// #define DYNAMIC_CLOUD_REF       // 开启：非 ENV_CUSTOM 且非 _3DSMAX_ 时，在程序化天空盒反射上叠加动态云层反射
// #define STYLE_CONST_TWEAK       // 开启：将全局风格常数暴露为可调参数；关闭：锁定为编译期 static const
// #define FORBID_FACTION_COLOR    // 开启：中立物体禁用阵营色混色与阵营色自发光，并避开 RecolorColor 引用
// #define SPECIAL_SAS_HEADER      // 开启：跳过 COMMON.FXH 默认 _SasGlobal，由外层 .fx 自行声明完整 _SasGlobal（如 MaxLocalLights = 8、RenderBin）
// #define _3DSMAX_                // 开启：3ds Max 预览模式（禁用阴影/云影/迷雾贴图采样，使用预览灯光与 MAXPREV technique）
//
// 外层扩展钩子（外层小 .fx 文件在 #include 本文件前定义对应宏与函数即可接入，零运行时分支开销）：
// #define CUSTOM_VS_UV_HOOK       // 需定义：void ModifyVertexUVAlpha(inout float4 mainTexUV, inout float vAlpha)
// #define CUSTOM_PS_MATERIAL_HOOK // 需定义：void ModifyMaterialPS(float4 mainTexUV, float vAlpha, float3 worldPE, float2 vPos, inout float3 N, float3 V, float time, inout float3 baseColor, inout float sm, inout float metalness, inout float3 extra_glow, inout float3 extra_cavity, inout float extra_alpha)
// #define CUSTOM_PS_M_HOOK        // 需定义：void ModifyMaterialPS_M(float4 mainTexUV, float vAlpha, inout float3 baseColor, inout float3 extra_glow, inout float extra_alpha)
// #define CUSTOM_SHADOW_ALPHA_HOOK// 需定义：void ModifyShadowAlphaPS(float4 mainTexUV, float vAlpha, inout float extra_alpha)

#include "COMMON.FXH"


// ============================================================================
// 环境镜面反射资源（严格互斥：#ifdef ENV_CUSTOM vs 动态云）
// ============================================================================

#ifdef ENV_CUSTOM

    #ifdef _3DSMAX_
        textureCUBE EnvironmentTexture SEMANTIC_3DSMAX(ReflectionMap)
        <
            string UIName = "PV_SKYBOX";
            string ResourceType = "Cube";
            bool ExportValue = false;
        >;
    #else
        texture EnvironmentTexture
        <
            string SasBindAddress = "Lanyi.EnvironmentTexture";
            string UIWidget = "None";
            string ResourceType = "Cube";
        >;
    #endif

    samplerCUBE EnvironmentTextureSampler
    <
        string Texture = "EnvironmentTexture";
        string SasBindAddress = "Lanyi.EnvironmentTexture";
        string UIWidget = "None";
        string ResourceType = "Cube";
    > = sampler_state {
        Texture = < EnvironmentTexture >;
        MinFilter = Linear;
        MagFilter = Linear;
        MipFilter = Linear;
        AddressU = Clamp;
        AddressV = Clamp;
        AddressW = Clamp;
    };

#endif // ENV_CUSTOM（非 ENV_CUSTOM 分支使用 COMMON.FXH 中已声明的 CloudTextureSampler）


// ============================================================================
// 标准材质贴图与外部可调风格参数
// ============================================================================

texture DiffuseTexture
<
    string UIName = "(BASE)DiffuseTexture";
    string ResourceMapType = "Normal";
    string TextureColorSpace = "Linear";
>;
// RGB: PBR 基础色 (Base Color)；A: 预留 Alpha Clip 通道（暂不启用 clip）
sampler2D DiffuseTextureSampler
<string Texture = "DiffuseTexture";> = sampler_state {
    Texture = < DiffuseTexture >;
    MinFilter = 2;     // D3DTEXF_LINEAR (1=POINT 点采样, 2=LINEAR 线性, 3=ANISOTROPIC 各向异性)
    MagFilter = 2;     // D3DTEXF_LINEAR (放大时线性插值)
    MipFilter = 2;     // D3DTEXF_LINEAR (Mip 层间三线性过渡，0=NONE, 1=POINT, 2=LINEAR)
    MaxAnisotropy = 4; // 各向异性最大采样倍数（仅 MinFilter=3 时生效）
    AddressU = Wrap;   // D3DTADDRESS_WRAP (U 方向平铺重复)
    AddressV = Wrap;   // D3DTADDRESS_WRAP (V 方向平铺重复)
};

texture SpecMap
<
    string UIName = "(SPM)SpecMap";
    string ResourceMapType = "Normal";
    string TextureColorSpace = "Linear";
>;
// R: 光滑度(感官粗糙度反转)  G: 金属度  B: 阵营色混色浓度  A: 发光度(EmissiveMultiplier < 0 时反转)
sampler2D SpecMapSampler
<string Texture = "SpecMap";> = sampler_state {
    Texture = < SpecMap >;
    MinFilter = 2;     // D3DTEXF_LINEAR (线性过滤)
    MagFilter = 2;     // D3DTEXF_LINEAR (线性放大)
    MipFilter = 2;     // D3DTEXF_LINEAR (三线性 Mip 过滤)
    MaxAnisotropy = 4; // 各向异性最大采样倍数（仅 MinFilter=3 时生效）
    AddressU = Wrap;   // D3DTADDRESS_WRAP (U 方向平铺重复)
    AddressV = Wrap;   // D3DTADDRESS_WRAP (V 方向平铺重复)
};

texture NormalMap SEMANTIC_3DSMAX(NormalMap)
<
    string UIName = "(NRM)NormalMap";
    string ResourceMapType = "Normal";
    string TextureColorSpace = "Linear";
>;
// RG: 切线空间法线 XY（假设 Z=1，忽略 B 通道，仅在世界空间做 normalize）；A: 环境光遮蔽 AO
sampler2D NormalMapSampler
<string Texture = "NormalMap";> = sampler_state {
    Texture = < NormalMap >;
    MinFilter = 2;   // D3DTEXF_LINEAR (线性过滤)
    MagFilter = 2;   // D3DTEXF_LINEAR (线性放大)
    MipFilter = 2;   // D3DTEXF_LINEAR (三线性 Mip 过滤)
    AddressU = Wrap; // D3DTADDRESS_WRAP (U 方向平铺重复)
    AddressV = Wrap; // D3DTADDRESS_WRAP (V 方向平铺重复)
};

// --- 单材质微调参数（始终暴露给材质面板） ---

float EmissiveMultiplier
<   string UIName = "EmissiveMultiplier(glow)"; float UIMin = -9.0; float UIMax = 9.0; float UIStep = 0.1;
> = 0.0;
// 自发光总乘子；写负数时自动反转读取 1 - spm.a

float BumpScale
<   string UIName = "BumpScale(NRM)";
    string UIWidget = "Slider";
    float UIMin = -8.0; float UIMax = 8.0; float UIStep = 0.1;
> = 1.5;
// 法线凹凸缩放，反了写负值，0 则关闭法线细节

#ifdef _3DSMAX_
bool PV_SwapTangentXY
<   string UIName = "PV_SwapTangentXY";
    bool ExportValue = false;
> = true;
// 仅 3ds Max 预览：控制是否互换视口切线与副切线，不随模型导出，不影响游戏编译分支
#endif // _3DSMAX_

// --- 全局风格化光照常数（默认值近似拟合 Substance Painter / 业界标准观感） ---
// 定义 STYLE_CONST_TWEAK 时暴露为可调参数（已按合理范围钳制 UIMin/UIMax）；未定义时锁定为编译期 static const

#ifdef STYLE_CONST_TWEAK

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
    > = 0.0;
    // 阵营色额外自发光亮度

    float K_fresnel
    <   string UIName = "K_fresnel"; float UIMin = 0.0; float UIMax = 0.5; float UIStep = 0.01;
    > = 0.05;
    // 非金属随光滑度叠加的白色 F0 补偿系数 (f0Boost = K_fresnel * sm，0.04 标准电介质 F0)

#else // STYLE_CONST_TWEAK

    static const float MinRoughness = 0.12; // spm.r = 1 时的最低（感官？）粗糙度，防止除零
    static const float K_diffuse    = 1.0;  // 直接光漫反射基准乘子
    static const float K_specular   = 0.25; // 直接光高光基准乘子
    static const float K_ambient    = 0.5;  // 环境漫反射补光乘子
    static const float K_skybox     = 0.8;  // 天空盒环境镜面反射乘子
    static const float K_extraHC    = 1.0;  // 阵营色额外自发光亮度
    static const float K_fresnel    = 0.05; // 标准电介质白色 F0 补偿系数

#endif // STYLE_CONST_TWEAK


// ============================================================================
// 顶点着色器（仅引用 COMMON.FXH，全四元数骨骼旋转，双骨骼软绑定禁用法线贴图）
// ============================================================================

struct VS_H_output
{
    float4 Position    : POSITION;   // 裁剪空间渲染坐标
    float4 VertexColor : COLOR0;     // RGB: AccentLight 顶点光照; A: 顶点/骨骼 Alpha
    float4 MainTexUV   : TEXCOORD0;  // XY: 主贴图 UV; ZW: 预留第二 UV
    float4 ShadowCS    : TEXCOORD1;  // 阴影裁剪空间坐标 (PS 中透视除法)
    float4 FogCloudUV  : TEXCOORD2;  // XY: 战争迷雾 UV; ZW: 云贴图 UV
    float3 WorldPE     : TEXCOORD3;  // 世界空间位置相对相机向量 (WorldP - EyePos)
    float3 WorldN      : TEXCOORD4;  // 世界法线 Z
    float3 WorldT      : TEXCOORD5;  // 世界切线 Y
    float3 WorldB      : TEXCOORD6;  // 世界副切线 X
    float3 CoordOBJ    : TEXCOORD7;  // 预留物体/骨骼空间坐标
};

#ifdef _3DSMAX_

struct VS_3dsmax_input
{
    float4 position    : POSITION;
    float4 normal      : NORMAL;
    float4 tangent     : TANGENT;
    float4 binormal    : BINORMAL;
    float4 texcoord    : TEXCOORD;
    float4 texcoordNEW : TEXCOORD1;
    float4 color       : COLOR;
};

VS_H_output VSforMAX(VS_3dsmax_input i)
{
    VS_H_output o;

    o.ShadowCS        = 0.0;
    o.FogCloudUV      = 0.0;
    o.VertexColor.rgb = PV_accentlight;                                              // 3ds Max 预览环境氛围光
    o.VertexColor.w   = PV_boneALPHA;                                                // 预览骨骼第 8 个 float（透明度或履带滚动）
    o.CoordOBJ        = i.position.xyz;

    // 3ds Max 视口切线与副切线按 PV_SwapTangentXY 控制是否互换
    float3 maxTangent  = (PV_SwapTangentXY) ? i.binormal.xyz : i.tangent.xyz;
    float3 maxBinormal = (PV_SwapTangentXY) ? i.tangent.xyz  : i.binormal.xyz;

    float4 WorldPosition = mul(i.position, MAXworld);
    o.WorldN             = mul(i.normal.xyz, (float3x3)MAXworld);
    o.WorldT             = mul(maxTangent,   (float3x3)MAXworld);
    o.WorldB             = mul(maxBinormal,  (float3x3)MAXworld);

    o.WorldPE   = WorldPosition.xyz - getEYEpos();                                   // 与游戏内一致输出相对相机向量
    o.MainTexUV = float4(i.texcoord.xy, i.texcoordNEW.xy);

#ifdef CUSTOM_VS_UV_HOOK
    ModifyVertexUVAlpha(o.MainTexUV, o.VertexColor.w);
#endif

    o.Position = mul(i.position, MAXwvp);
    return o;
}

#else // _3DSMAX_

struct VS_H_unified_input
{
    float4 position0    : POSITION0;
    float4 position1    : POSITION1;
    float4 normal0      : NORMAL0;
    float4 normal1      : NORMAL1;
    float4 tangent0     : TANGENT0;
    float4 binormal0    : BINORMAL0;
    float4 blendindices : BLENDINDICES;
    float4 blendweight  : BLENDWEIGHT;
    float4 texcoord     : TEXCOORD0;
    float4 texcoordNEW  : TEXCOORD1;
    float4 color        : COLOR;
};

VS_H_output VS_H_Unified(VS_H_unified_input i, uniform int BonePerVertex)
{
    VS_H_output o;
    float4 WorldPosition = float4(0.0, 0.0, 0.0, 1.0);
    float3 WorldP        = 0.0;

    o.WorldN      = 0.0;
    o.WorldT      = 0.0;
    o.WorldB      = 0.0;
    o.VertexColor = i.color;
    o.MainTexUV   = float4(i.texcoord.xy, i.texcoordNEW.xy);
    o.CoordOBJ    = i.position0.xyz;

    if (BonePerVertex == 0)
    {
        // 0 骨骼（刚体网格）
        WorldP   = mul(float4(i.position0.xyz, 1.0), World);
        o.WorldN = mul(i.normal0.xyz,   (float3x3)World);
        o.WorldT = mul(i.tangent0.xyz,  (float3x3)World);
        o.WorldB = mul(i.binormal0.xyz, (float3x3)World);
    }
    else if (BonePerVertex == 1)
    {
        // 1 骨骼（硬绑定）：全部改用四元数旋转
        int    BoneIndex = floor(i.blendindices.x * 2.0);
        float4 boneQuat  = WorldBones[BoneIndex];
        float4 boneOff   = WorldBones[BoneIndex + 1];

        WorldP   = QuaternionRotate(boneQuat, i.position0.xyz) + boneOff.xyz;
        o.WorldN = QuaternionRotate(boneQuat, i.normal0.xyz);
        o.WorldT = QuaternionRotate(boneQuat, i.tangent0.xyz);
        o.WorldB = QuaternionRotate(boneQuat, i.binormal0.xyz);
        o.VertexColor.w *= boneOff.w;
    }
    else if (BonePerVertex == 2)
    {
        // 2 骨骼（软绑定）：取消切线空间，仅计算法线并置零切线以禁用法线贴图
        int2   BoneIndex = floor(i.blendindices.xy * 2.0);
        float4 q0        = WorldBones[BoneIndex.x];
        float4 q1        = WorldBones[BoneIndex.y];
        float4 off0      = WorldBones[BoneIndex.x + 1];
        float4 off1      = WorldBones[BoneIndex.y + 1];

        float3 wp0 = QuaternionRotate(q0, i.position0.xyz) + off0.xyz;
        float3 wp1 = QuaternionRotate(q1, i.position1.xyz) + off1.xyz;
        float3 wn0 = QuaternionRotate(q0, i.normal0.xyz);
        float3 wn1 = QuaternionRotate(q1, i.normal1.xyz);

        WorldP   = lerp(wp1, wp0, i.blendweight.x);
        o.WorldN = lerp(wn1, wn0, i.blendweight.x);
        o.WorldT = float3(0.0, 0.0, 0.0);                                            // 软绑定切线极易扭曲，输出 0 使法线贴图自动失效
        o.WorldB = float3(0.0, 0.0, 0.0);
        o.VertexColor.w *= lerp(off1.w, off0.w, i.blendweight.x);
        o.CoordOBJ = WorldP - WorldBones[1].xyz;
    }

    WorldPosition.xyz = WorldP;
    o.WorldPE         = WorldP - getEYEpos();                                        // 输出世界空间相对相机向量
    o.WorldN          = normalize(o.WorldN);
    o.VertexColor.rgb = getAccentLight(o.WorldN);

    o.ShadowCS        = mul(WorldPosition, ShadowMapWorldToShadow);
    o.FogCloudUV.xy   = getWarfogUV(WorldPosition);
    o.FogCloudUV.zw   = getCloudUV(WorldPosition);

#ifdef CUSTOM_VS_UV_HOOK
    ModifyVertexUVAlpha(o.MainTexUV, o.VertexColor.w);
#endif

    o.Position = mul(WorldPosition, getVPmatrix());
    return o;
}

struct VS_Shadow_unified_input
{
    float4 position0    : POSITION0;
    float4 position1    : POSITION1;
    float4 blendindices : BLENDINDICES;
    float4 blendweight  : BLENDWEIGHT;
    float4 texcoord     : TEXCOORD0;
    float4 texcoordNEW  : TEXCOORD1;
    float4 color        : COLOR;
};

struct VS_ShadowMaker_output
{
    float4 Position  : POSITION;
    float  Valpha    : COLOR0;
    float4 MainTexUV : TEXCOORD0;
    float4 ClipSpace : TEXCOORD1;
};

VS_ShadowMaker_output VS_ShadowMaker_Unified(VS_Shadow_unified_input i, uniform int BonePerVertex)
{
    VS_ShadowMaker_output o;
    float4 WorldPosition = float4(0.0, 0.0, 0.0, 1.0);

    o.MainTexUV = float4(i.texcoord.xy, i.texcoordNEW.xy);
    o.Valpha    = i.color.w;

    if (BonePerVertex == 0)
    {
        WorldPosition.xyz = mul(float4(i.position0.xyz, 1.0), World);
    }
    else if (BonePerVertex == 1)
    {
        int    BoneIndex = floor(i.blendindices.x * 2.0);
        float4 boneQuat  = WorldBones[BoneIndex];
        float4 boneOff   = WorldBones[BoneIndex + 1];

        WorldPosition.xyz = QuaternionRotate(boneQuat, i.position0.xyz) + boneOff.xyz;
        o.Valpha *= boneOff.w;
    }
    else if (BonePerVertex == 2)
    {
        int2   BoneIndex = floor(i.blendindices.xy * 2.0);
        float4 q0        = WorldBones[BoneIndex.x];
        float4 q1        = WorldBones[BoneIndex.y];
        float4 off0      = WorldBones[BoneIndex.x + 1];
        float4 off1      = WorldBones[BoneIndex.y + 1];

        float3 wp0 = QuaternionRotate(q0, i.position0.xyz) + off0.xyz;
        float3 wp1 = QuaternionRotate(q1, i.position1.xyz) + off1.xyz;

        WorldPosition.xyz = lerp(wp1, wp0, i.blendweight.x);
        o.Valpha *= lerp(off1.w, off0.w, i.blendweight.x);
    }

#ifdef CUSTOM_VS_UV_HOOK
    ModifyVertexUVAlpha(o.MainTexUV, o.Valpha);
#endif

    o.Position  = mul(WorldPosition, getVPmatrix());
    o.ClipSpace = o.Position;
    return o;
}

struct VS_M_output
{
    float4 Position    : POSITION;
    float4 VertexColor : COLOR0;     // RGB: i.color.rgb * shroud * TintColor; A: 顶点/骨骼 Alpha
    float4 MainTexUV   : TEXCOORD0;
    float3 WorldPE     : TEXCOORD1;
};

VS_M_output VS_M_Unified(VS_Shadow_unified_input i, uniform int BonePerVertex)
{
    VS_M_output o;
    float4 WorldPosition = float4(0.0, 0.0, 0.0, 1.0);
    float  vAlpha        = i.color.w;

    o.MainTexUV = float4(i.texcoord.xy, i.texcoordNEW.xy);

    if (BonePerVertex == 0)
    {
        WorldPosition.xyz = mul(float4(i.position0.xyz, 1.0), World);
    }
    else if (BonePerVertex == 1)
    {
        int    BoneIndex = floor(i.blendindices.x * 2.0);
        float4 boneQuat  = WorldBones[BoneIndex];
        float4 boneOff   = WorldBones[BoneIndex + 1];

        WorldPosition.xyz = QuaternionRotate(boneQuat, i.position0.xyz) + boneOff.xyz;
        vAlpha *= boneOff.w;
    }
    else if (BonePerVertex == 2)
    {
        int2   BoneIndex = floor(i.blendindices.xy * 2.0);
        float4 q0        = WorldBones[BoneIndex.x];
        float4 q1        = WorldBones[BoneIndex.y];
        float4 off0      = WorldBones[BoneIndex.x + 1];
        float4 off1      = WorldBones[BoneIndex.y + 1];

        float3 wp0 = QuaternionRotate(q0, i.position0.xyz) + off0.xyz;
        float3 wp1 = QuaternionRotate(q1, i.position1.xyz) + off1.xyz;

        WorldPosition.xyz = lerp(wp1, wp0, i.blendweight.x);
        vAlpha *= lerp(off1.w, off0.w, i.blendweight.x);
    }

#ifdef CUSTOM_VS_UV_HOOK
    ModifyVertexUVAlpha(o.MainTexUV, vAlpha);
#endif

    float2 fogUV       = getWarfogUV(WorldPosition);
    float3 shroudColor = tex2Dlod(ShroudTextureSampler, float4(fogUV, 0.0, 0.0)).rgb;
    o.VertexColor      = float4(i.color.rgb * shroudColor * TintColor, vAlpha);
    o.WorldPE          = WorldPosition.xyz - getEYEpos();
    o.Position         = mul(WorldPosition, getVPmatrix());
    return o;
}

#endif // _3DSMAX_


// ============================================================================
// 像素着色器输入结构（对应上方 VS_H_output）
// ============================================================================

struct PS_H_input
{
    float4 VertexColor : COLOR0;    // 顶点光照 (AccentLight 累积值) 与顶点 Alpha
    float4 MainTexUV   : TEXCOORD0; // XY: 主贴图 UV; ZW: 预留第二 UV (损伤图等)
    float4 ShadowCS    : TEXCOORD1; // 阴影裁剪空间坐标 (PS 中需透视除法)
    float4 FogCloudUV  : TEXCOORD2; // XY: 战争迷雾 UV; ZW: 云贴图 UV
    float3 WorldPE     : TEXCOORD3; // 世界空间位置相对相机向量 (WorldP - EyePos)
    float3 WorldN      : TEXCOORD4; // 世界法线 Z
    float3 WorldT      : TEXCOORD5; // 世界切线 Y
    float3 WorldB      : TEXCOORD6; // 世界副切线 X
    float2 vPos        : VPOS ;     // 屏幕像素位置 
};


// ============================================================================
// 主像素着色器（高画质唯一分支，直接内联全部算法）
// ============================================================================

float4 PS_H_UNIFIED(PS_H_input i) : COLOR
{
    float4 OUTCOLOR = float4(0.0, 0.0, 0.0, 1.0); // 安全初始化像素输出颜色与默认不透明 Alpha

    // ------------------------------------------------------------------------
    // 1. 三张标准贴图采样 + 后续扩展接口初始化
    // ------------------------------------------------------------------------
    float4 dif = tex2D(DiffuseTextureSampler, i.MainTexUV.xy); // 采样基础色贴图 (RGB=BaseColor, A=Clip预留)
    float4 spm = tex2D(SpecMapSampler,        i.MainTexUV.xy); // 采样材质通道图 (R=光滑, G=金属, B=阵营色, A=发光)
    float4 nrm = tex2D(NormalMapSampler,      i.MainTexUV.xy); // 采样法线与 AO 贴图 (RG=切线XY, A=AO)

    float3 extra_glow   = 0.0;  // [扩展接口] 额外自发光累加项 (后续可接入建筑烧红 光照图 )
    float3 extra_cavity = 1.0;  // [扩展接口] 额外腔体遮蔽乘子 (后续可接入损伤变暗等)
    float  extra_alpha  = dif.a * OpacityOverride; // 汇总贴图 Alpha 与整体不透明度，不做提前 clip，交由 RenderState 控制

    // ------------------------------------------------------------------------
    // 2. 世界空间法线（Z=1，忽略 B 通道，仅在世界空间 normalize）、视线与反射向量
    // ------------------------------------------------------------------------
    float3 vertexN = normalize(i.WorldN);                                            // 顶点法线插值后长度会变短，先归一以便拉扯切线和判断背光面
    float2 nrmXY   = (nrm.xy * 2.0 - 1.0) * (-BumpScale);                            // 将 [0,1] 法线 XY 映射到 [-1,1] 并按 BumpScale 缩放/翻转凹凸方向
    float3 N       = normalize(vertexN + nrmXY.x * i.WorldB + nrmXY.y * i.WorldT);   // 假设切线 Z=1 直接拉扯世界法线（2 骨骼软绑定下 WorldT/B=0，自然退化为 vertexN）

    // 注意：内联 VS 输出的是 WorldPE = WorldP - EyePos，取反得到表面指向相机方向 V
    float3 V     = normalize(-i.WorldPE);                                            // 表面指向眼睛的单位视线向量

    // ------------------------------------------------------------------------
    // 3. 基础色、阵营色混合、自发光、金属度、粗糙度序列表与 F0 解包
    // ------------------------------------------------------------------------
#ifndef FORBID_FACTION_COLOR
    float3 realHC    = (HasRecolorColors) ? RecolorColor : float3(1.0, 1.0, 1.0);    // 有阵营色时取玩家色，中立/无阵营色保持白色 1.0
    float3 baseColor = dif.rgb * lerp(1 , realHC, spm.b);         // 按 spm.b 浓度将贴图基础色染向玩家阵营色
#else
    float3 baseColor = dif.rgb;                                                      // 禁用阵营色时直接使用贴图基础色（不引用 RecolorColor）
#endif // FORBID_FACTION_COLOR
    baseColor *= baseColor;     // Gamma 2.0 平方近似 sRGB -> 线性空间，避免昂贵的 pow(c, 2.2)

    // 自发光：EmissiveMultiplier < 0 时反转读取 spm.a (1 - spm.a)
    float emissiveChannel = (EmissiveMultiplier < 0.0) ? (1.0 - spm.a) : spm.a;      // 负乘子自动反相遮罩，兼容不同贴图规范
    extra_glow += baseColor * (emissiveChannel * abs(EmissiveMultiplier));           // 以基础色乘自发光通道与绝对强度累加
#ifndef FORBID_FACTION_COLOR
    extra_glow += realHC * (spm.b * K_extraHC);                                      // 阵营色额外自发光增量，直接叠加避免污染漫反射
#endif // FORBID_FACTION_COLOR

    float  AOchannel           = nrm.a;                                              // NormalMap Alpha 作为环境光遮蔽 (AO)
    float  sm                  = spm.r;                                              // 光滑度 0..1 (感官粗糙度之反转)
    float  metalness           = spm.g;                                              // 金属度 0..1

#ifdef CUSTOM_PS_MATERIAL_HOOK
    ModifyMaterialPS(
        i.MainTexUV, i.VertexColor.w, i.WorldPE, i.vPos, N, V, Time,
        baseColor, sm, metalness, extra_glow, extra_cavity, extra_alpha
    );
#endif // CUSTOM_PS_MATERIAL_HOOK

    float3 R                   = reflect(-V, N);                                     // 在材质扩展钩子之后计算反射向量（支持特效微调法线 N）
    float  perceptualRoughness = lerp(1.0, MinRoughness, sm);                         // 先在感官粗糙度空间用 MinRoughness 与 spm.r 做 lerp (保证 >0)
    float  linearRoughness     = perceptualRoughness * perceptualRoughness;          // 再平方转换为线性/角度粗糙度 alpha，供天空盒与高光共用
    float3 diffuseColor        = baseColor * (1 - metalness);  // 纯金属无漫反射，按金属度线性衰减至 0
    float  gTermCap            = sm * sm;                                                 // 粗糙边缘压制因子：spm.r=0 时严格归 0 守住纯黑接缝/孔洞

    // 理想非金属基础 F0=0，随光滑度叠加 (K_fresnel * spm.r)^2 白色补偿
    float  f0Boost = K_fresnel * sm;                                                  // 补偿强度随光滑度线性起步，最粗糙面 (s=0) 无补偿
    float3 f0 = saturate(baseColor * metalness + f0Boost.xxx);                       // 金属继承 baseColor、非金属基数为 0，叠加补偿后钳位 <=1.0

    // ------------------------------------------------------------------------
    // 4. 阳光与点光源共用的简化高光粗糙度参数（零常数，严格 90 度截断）
    //    说明：简化版采用平方后的线性粗糙度（linearRoughness = r^2）的倒数平方 1/alpha^2 (= 1/r^4)；
    //          sm=0 时 specOOA=1.0 恰好落在 90 度截断，避免 90 度以上背面泛白雾感
    // ------------------------------------------------------------------------
    float linearGloss = 1.0 / linearRoughness;                                       // 线性粗糙度的倒数 (1 / alpha = 1 / perceptualRoughness^2)
    float specOOA     = linearGloss ;     // 也换成感官值替代了，原本乘两次     // 1 / alpha^2 = 1 / r^4, sm=0 时严格落在 1.0（90度截断避免泛白）
    float specPeak    = specOOA * K_specular;                                        // 仅维护同函数内部的亮度-散布度反比关系，全局亮度统一交由 K_specular 调节

    // ------------------------------------------------------------------------
    // 5. 环境光漫反射（统一顶点光照）+ 环境镜面反射（#ifdef ENV_CUSTOM 互斥分支）
    // ------------------------------------------------------------------------
    // 环境光与点光源共用的 Fresnel Mask（sin^2(theta_VN) = 0.5 - 0.5 * dot(V, R)，与阳光 Fresnel 写法统一）
    float  sin2Theta_env = 0.5 - 0.5 * dot(V, R);                                    // 直接用 dot(V, R) 将 [-1,1] 映射到 [1,0]，代码更直观
    float  f_env = sin2Theta_env * sin2Theta_env;                                    // 4 次方收窄正面视角区，保持直视面洁净
    f_env *= f_env;                                                                  // 8 次方逼近 Schlick 五次方边缘曲线
    f_env *= gTermCap;                                                               // 乘粗糙压制因子：哑光面与纯黑接缝处不泛白边
    float3 fresnelMask_env = lerp(f0, float3(1.0, 1.0, 1.0), f_env);                 // 正面取 F0，掠射边缘向白色 1.0 插值

    // 统一的环境漫反射：直接接收 VS 累积的顶点 AccentLight + 地编环境光
    float3 irradi_color = (i.VertexColor.rgb + AmbientLightColor) * K_ambient;       // 合并 VS 两个方向氛围光与全局环境光并乘环境强度

#ifdef ENV_CUSTOM
    // [Corona Mod 预过滤天空盒分支] cmft: mipCount=9 (maxMip=8), glossScale=17, glossBias=3, 对数映射到 0..8 Mip 层
    float  skyboxMip = log2(linearRoughness) + 8 ;      
    //  log2(linearRoughness) * 0.941176 + 8.941176; // 16/17, 152/17  // * (2.0 * 8.0 / 16.0) + (8.0 * (17.0 + 3.0 ) / 16.0);                  
    float3 skybox_color = texCUBElod(EnvironmentTextureSampler, float4(R, skyboxMip)).rgb; // 显式 Mip 采样预过滤天空盒
    skybox_color *= skybox_color;                                                    // Gamma 2.0 平方近似 sRGB -> 线性解码
#else  // ENV_CUSTOM
    // [ARPBR 动态云层与程序化天空盒分支] 拟合模糊地平线与上下半球 + ExactDome 云反射
    float3 upper_color  = i.VertexColor.rgb + AmbientLightColor;                                                // 上半球天空颜色取环境光与氛围光之和
    float3 lower_color  = AmbientLightColor ;                                                // 下半球地面反射：保留半暗环境底色
    float3 skybox_color = lerp(lower_color, upper_color, saturate(R.z * linearGloss + 0.5));             // 按 R.z 仰角与光滑锐度混合上下半球，模拟模糊地平线

    #if defined(DYNAMIC_CLOUD_REF) && !defined(_3DSMAX_)  // 仅开启 DYNAMIC_CLOUD_REF 且非预览时叠加动态云反射
        float4 cloudProj    = R.xyzz * Cloud.WorldPositionMultiplier_XYZZ;                                      // 用引擎云缩放矩阵将单位反射向量 R 投影到云 UV 增量空间
        float2 refCloudUV   = i.FogCloudUV.zw + (cloudProj.xy - cloudProj.zw) * 2048;                         // 2048 为固定天穹投影距离，保证 R==Lsun 对齐且无 R.z=0 除零
        float  cloudMip     = log2(linearRoughness) + 5 ;                             // 假设云图 256x256：log2(linearRoughness * 0.125 * 256) = log2(alpha) + 5
        float3 refCloud     = tex2Dlod(CloudTextureSampler, float4(refCloudUV, 0.0, cloudMip)).rgb;             // 用显式 Mip 采样替代 tex2Dgrad，省去梯度寄存器构造
        float3 cloudRefMult = lerp(float3(1.0, 1.0, 1.0), refCloud, saturate(R.z));                             // 仅上半球 (R.z>0) 叠加云影，朝地面的反射淡出回 1.0
        skybox_color *= cloudRefMult * cloudRefMult;                                                            // 平方线性化云影乘子并调制程序化天空盒
    #endif
#endif // ENV_CUSTOM

    float3 ambientALL = (irradi_color * diffuseColor + skybox_color * fresnelMask_env * K_skybox) * AOchannel; // 直接叠加环境漫反射与天空盒反射，并统一乘以 AO

    // ------------------------------------------------------------------------
    // 6. 阳光光照：三线性 PCF 阴影 + 云影 + 独立阳光 Fresnel + 简化高光
    // ------------------------------------------------------------------------
    float3 Lsun           = getSUNdir();                                             // 获取指向太阳的单位方向向量
    float3 SUNcolor       = getSUNcolor();                                           // 获取太阳光基础颜色
    //float  vertex_suntilt = dot(vertexN, Lsun);                      // 弃用：用未扰动顶点法线检查三角形自身是否背对太阳，防止法线图漏光
    float  sun_tilt       = dot(N, Lsun);                                            // 逐像素法线与阳光夹角余弦 (Lambert)
    float  sunMask        = (sun_tilt > 0.0) ? 1.0 : 0.0;    // 背光面屏蔽（已弃用：双法线均向阳才计算阳光光照与阴影） (sun_tilt > 0.0 && vertex_suntilt > 0.0)

#ifndef _3DSMAX_
    // 阴影三线性 PCF 柔和化（采用新版 TrilinearShadowPCF 算法，直接 swizzle SM4 省去构造 offset）
    if (HasShadow)
    {
        float3 ShadowMapUV  = i.ShadowCS.xyz / i.ShadowCS.w;                                  // 透视除法得到 [0,1] 阴影图 UV 与深度
        float4 SM4          = Shadowmap_Zero_Zero_OneOverMapSize_OneOverMapSize;              // (0, 0, 1/MapSize, 1/MapSize)，直接 swizzle 构造四向偏移
        float2 fractionalUV = frac(ShadowMapUV.xy / SM4.w);                                   // 计算采样点在 2x2 阴影纹素网格内的小数插值权重

        float4 samples;                                                                       // 采集周围 2x2 四个最近阴影图深度（ps_3_0 分支内须用 tex2Dlod）
        samples.x = tex2Dlod(ShadowMapSampler, float4(ShadowMapUV.xy,          0.0, 0.0)).x;  // LU (0, 0)
        samples.y = tex2Dlod(ShadowMapSampler, float4(ShadowMapUV.xy + SM4.yz, 0.0, 0.0)).x;  // LD (0, 1/N)
        samples.z = tex2Dlod(ShadowMapSampler, float4(ShadowMapUV.xy + SM4.zx, 0.0, 0.0)).x;  // RU (1/N, 0)
        samples.w = tex2Dlod(ShadowMapSampler, float4(ShadowMapUV.xy + SM4.zw, 0.0, 0.0)).x;  // RD (1/N, 1/N)

        // 深度差转受光比例：255 对应 1/255 ≈ 0.0039 柔和过渡范围，+0.25 对应 0.25/255 ≈ 0.001 起始深度偏移（接近原版 0.0015）
        float4 sunlightquad = saturate((samples - ShadowMapUV.z) * 255.0 + 0.25);
        float2 bLR = lerp(sunlightquad.xy, sunlightquad.zw, fractionalUV.x);                  // 水平双线性插值
        float  bUD = lerp(bLR.x, bLR.y, fractionalUV.y);                                      // 垂直双线性插值 (1=全阳光, 0=全阴影)
        SUNcolor *= bUD;                                                                      // 阴影衰减直接乘到阳光颜色
    }

    // 阳光云影采样（与动态云反射中的 R==Lsun 处严格对齐）
    float3 cloudcolor = tex2D(CloudTextureSampler, i.FogCloudUV.zw).rgb;             // 读取地表投影云影灰度/颜色
    SUNcolor *= cloudcolor * cloudcolor;                                             // 平方转回线性亮度并遮蔽太阳光
#endif // _3DSMAX_

    // 阳光独立计算的 Fresnel 项（半角 sin^2(theta_VH) = 0.5 - 0.5 * dot(V, Lsun)）
    float  sin2Theta_sun = 0.5 - 0.5 * dot(V, Lsun);                                 // 把 dot(V,Lsun)∈[-1,1] 安全映射到 [1,0] 防止背光溢出
    float  f_sun = sin2Theta_sun * sin2Theta_sun;                                    // 4 次方收窄正面 Fresnel 增亮区
    // f_sun *= f_sun;                                    // （可能弃用） 8 次方逼近 Schlick 曲线
    f_sun *= gTermCap;                                    // 粗糙度压制阳光掠射边缘泛白
    float3 fresnelMask_sun = lerp(f0, float3(1.0, 1.0, 1.0), f_sun);                 // 阳光专用的 Fresnel 乘子

    // [简化抛物线高光] 展开版 hp_specdist：与点光源共用 specOOA / specPeak
    float sunLobe = saturate(dot(R, Lsun) * specOOA - specOOA + 1.0);                // 展开版抛物线高光裁剪，90 度及张角外钳位到 0
    float sunSpec = (sunLobe * sunLobe) * specPeak;                                  // 平方制造外边缘零斜率平滑拖尾并乘聚焦峰值
    float3 diffuseTerm = diffuseColor * K_diffuse;                                   // 预乘漫反射反照率与风格系数，供阳光与点光源共用
    float3 sunALL      = (diffuseTerm * saturate(sun_tilt) + sunSpec * fresnelMask_sun) // 仅漫反射乘 Lambert，高光不乘 N·L（由 sunMask 做背光硬截断）
                       * (SUNcolor * sunMask);                                       // 统一乘以阳光颜色与 sun_tilt > 0 硬截断屏蔽

    // ------------------------------------------------------------------------
    // 7. 点光源循环：先累积光照强度，循环外统一乘贴图颜色与 Fresnel Mask
    // ------------------------------------------------------------------------
    float3 WorldP      = i.WorldPE + getEYEpos();                                    // 从相对相机坐标还原世界坐标以计算到各个点光源的距离
    float3 PLdiffLight = 0.0;                                                        // 累积所有有效点光源的漫反射入射光强
    float3 PLspecLight = 0.0;                                                        // 累积所有有效点光源的高光入射光强

    for (int itpl = 0; itpl < min(8, NumPointLights); itpl++)
    {
        float3 PLpos      = PointLight[itpl].Position - WorldP;                      // 点光源相对表面向量
        float3 PLcolor    = PointLight[itpl].Color;                                  // 点光源颜色
        float  PLrangeMAX = PointLight[itpl].Range_Inner_Outer.y;                    // 点光源最大照射半径

    #ifdef _3DSMAX_
        PLpos      = PV_pointlightPOS - WorldP;
        PLcolor    = PV_pointlightCOLOR;
        PLrangeMAX = PV_pointlightRANGE;
    #endif

        if (PLrangeMAX < 1.0) { continue; }                                          // 跳过无效或半径过小的点光源
        float3 PLrelative = PLpos / PLrangeMAX;                                      // 归一化到点光源半径空间，边界模长恰好为 1
        float  PLdist     = length(PLrelative);                                      // 计算 [0..1] 归一化距离
        if (PLdist > 1.0) { continue; }                                              // 超出光照半径外跳过
        //if (PLdist < 1e-4) { PLdiffLight += PLcolor; continue; }      //暂时忽视： 与光源几乎重合时补全完整光源漫反射亮度后跳过

        float3 PLL    = PLrelative / PLdist;                                         // 在半径空间内完成单位化，确保得到模长为 1 的方向向量
        float  PLtilt = dot(PLL, N);                                                 // 点光源 Lambert 受光余弦
        if (PLtilt <= 0.0) { continue; }                                             // 背光面直接跳过高光与衰减计算

        float  plLobe  = saturate(dot(R, PLL) * specOOA - specOOA + 1);              // 复用与阳光一致的简化高光斜率做快速裁剪
        float  plRem   = 1.0 - PLdist;                                               // 距外圈边界的剩余归一化距离
        float  decay   = (plRem * plRem) * (plRem * (1.0 + 3.0 * PLdist));           // 非对称四次 Hermite：(1-d)^3*(1+3d)，两端斜率为 0 的慢-快-慢曲线
        float3 plAtten = PLcolor * decay;                                            // 仅含距离衰减的点光源入射光强（高光不再乘 PLtilt）

        PLdiffLight += plAtten * PLtilt;                                             // 漫反射光强乘 Lambert，延后到循环外统一乘 diffuseTerm
        PLspecLight += plAtten * (plLobe * plLobe);                                  // 高光光强仅按距离衰减叠加（已在上方由 PLtilt <= 0 硬截断）

    #ifdef _3DSMAX_
        break;
    #endif
    }

    float3 PLtotal = PLdiffLight * diffuseTerm + PLspecLight * (fresnelMask_env * specPeak); // 循环外统一应用漫反射反照率、风格系数、环境 Fresnel Mask 与高光峰值

    // ------------------------------------------------------------------------
    // 8. 最终混色、战争迷雾、整体染色与预览输出
    // ------------------------------------------------------------------------
    OUTCOLOR.rgb = (ambientALL + sunALL + PLtotal) * extra_cavity ;      // ALL BRDF

#ifndef _3DSMAX_
    OUTCOLOR.rgb *= tex2D(ShroudTextureSampler, i.FogCloudUV.xy).rgb;                // 乘以战争迷雾（黑色未探索区）
#endif

    OUTCOLOR.rgb += extra_glow ;  // GLOW IN FOG
    OUTCOLOR.rgb *= TintColor;                                                       // 乘以引擎整体染色（选中高亮等）
    OUTCOLOR.a    = saturate(extra_alpha);                                           // 统一输出混合后的最终 Alpha，由 Pass RenderState 的 AlphaTest/AlphaBlend 决定裁剪或半透明

#ifdef _3DSMAX_
    if (PV_SRGB) { OUTCOLOR.rgb = sqrt(saturate(OUTCOLOR.rgb)); }                    // 预览勾选 PV_SRGB 时用 sqrt 近似线性 -> sRGB 输出
#endif

    return OUTCOLOR;
}


#ifndef _3DSMAX_
// ============================================================================
// 阴影贴图像素着色器
// ============================================================================

float4 PS_ShadowMaker_NoAlphaTest(VS_ShadowMaker_output i) : COLOR
{
    return (i.ClipSpace.z / i.ClipSpace.w);
}

float4 PS_ShadowMaker_AlphaTest(VS_ShadowMaker_output i) : COLOR
{
    float extra_alpha = tex2D(DiffuseTextureSampler, i.MainTexUV.xy).a * OpacityOverride;
#ifdef CUSTOM_SHADOW_ALPHA_HOOK
    ModifyShadowAlphaPS(i.MainTexUV, i.Valpha, extra_alpha);
#endif
    clip(extra_alpha - 0.375); // 浮点阴影图无硬件 AlphaTest，沿用官方 96/255 阈值模拟裁剪
    return (i.ClipSpace.z / i.ClipSpace.w);
}

// ============================================================================
// 中画质简化像素着色器 (Default_M)：无 sRGB 转换、无点光源/云影/阴影/镜面/AO/风格常数
// ============================================================================

struct PS_M_input
{
    float4 VertexColor : COLOR0;
    float4 MainTexUV   : TEXCOORD0;
    float3 WorldPE     : TEXCOORD1;
};

float4 PS_M_UNIFIED(PS_M_input i) : COLOR
{
    float4 dif = tex2D(DiffuseTextureSampler, i.MainTexUV.xy);
    float4 spm = tex2D(SpecMapSampler,        i.MainTexUV.xy);

#ifndef FORBID_FACTION_COLOR
    float3 realHC    = (HasRecolorColors) ? RecolorColor : float3(1.0, 1.0, 1.0);
    float3 baseColor = dif.rgb * lerp(1.0, realHC, spm.b);
#else
    float3 baseColor = dif.rgb;
#endif // FORBID_FACTION_COLOR

    float  emissiveChannel = (EmissiveMultiplier < 0.0) ? (1.0 - spm.a) : spm.a;
    float3 extra_glow      = baseColor * (emissiveChannel * min(abs(EmissiveMultiplier), 2.0));
    float  extra_alpha     = dif.a * OpacityOverride;

#ifdef CUSTOM_PS_M_HOOK
    ModifyMaterialPS_M(i.MainTexUV, i.VertexColor.a, baseColor, extra_glow, extra_alpha);
#endif // CUSTOM_PS_M_HOOK

    float3 flatN = normalize(cross(ddx(i.WorldPE), ddy(i.WorldPE)));
    flatN        = (dot(flatN, -i.WorldPE) < 0.0) ? -flatN : flatN;

    float  sunLambert = saturate(dot(flatN, getSUNdir()));
    float3 litColor   = baseColor * (AmbientLightColor + getSUNcolor() * sunLambert);

    litColor = litColor * i.VertexColor.rgb + extra_glow * TintColor;
    return float4(litColor, saturate(extra_alpha));
}
#endif // _3DSMAX_


// ============================================================================
// Techniques（核心文件仅保留 3ds Max 预览 MAXPREV；游戏内 Default 与 _CreateShadowMap 由外层小 .fx 定义）
// ============================================================================

#ifdef _3DSMAX_

technique MAXPREV
{
    pass p0
    {
        VertexShader     = compile vs_3_0 VSforMAX();
        PixelShader      = compile ps_3_0 PS_H_UNIFIED();
        ZEnable          = 1;
        ZFunc            = D3DCMP_LESSEQUAL;
        ZWriteEnable     = 1;
        CullMode         = D3DCULL_CW;
        SrcBlend         = D3DBLEND_SRCALPHA;
        DestBlend        = D3DBLEND_INVSRCALPHA;
        AlphaFunc        = D3DCMP_GREATEREQUAL;
        AlphaRef         = 0x60 ;
        AlphaBlendEnable = (OpacityOverride < 0.99); // MAX不受运行时绑定寄存器限制
        AlphaTestEnable  = (AlphaTestEnable);
    }
}

#endif // _3DSMAX_
