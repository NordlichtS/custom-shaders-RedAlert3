// ==============================
// this file can be called anywhere and requires no global variable
// 注意：本文件为着色器光照算法的数学草稿 (Math Draft)，不会被直接 #include 进最终着色器代码。
// 所有草稿函数均采用 void 返回值与 out_* 变量 + [OUT] 注释标记输出（无 return 语句），方便随时修改测试。

/*
设计约定 / Design Notes:
- 风格化管线原则 (Stylized Non-PBR):
    无需专门维持写实能量守恒（不扣除 (1 - Fresnel) 对漫反射的削减），
    所有直接光漫反射、直接光高光、环境漫反射、天空盒镜面反射、点光源全部直接叠加，数学上更直观且易配合滤镜调色。
- 高光分工:
    阳光反射：简化版 R·L GGX（specularReflectGGX），高光锋利、拖尾自然；
    点光源反射：超轻量还原自研 hp_specdist（specularPointLight_HP_LoopFast），循环内 0 除法、仅 3~4 条 ALU。
- 向量约定 (均需为单位向量 / normalized):
    L = 表面指向光源 (surface -> light)
    N = 表面法线 (surface normal)
    V = 表面指向相机 (surface -> eye)
    R = reflect(-V, N) 反射视线向量 (reflected view vector)
- 贴图规范 (SPM channels):
    spm.r = smoothness (感官粗糙度之反转 0..1; roughness = lerp(1, MinRoughness, spm.r))
    spm.g = metalness  (金属度 0..1)
    spm.b = faction / House Color mask (玩家标志色浓度 / 阵营色遮罩)
- 外部可调风格参数 (参考 PBR5-10-objects-CORONA.FX 第 141-219 行，函数内部零 Magic Constant):
    MinRoughness : spm.r = 1 时的最低感官粗糙度 (如 0.25)
    K_diffuse    : 直接光漫反射乘子 (如 0.8)
    K_specular   : 直接光高光基础乘子，对应 roughness = 1 处的峰值缩放 (如 0.2)
    K_ambient    : 环境漫反射乘子 (如 0.4)
    K_skybox     : 天空盒环境镜面反射整体乘子 (如 0.7)
    K_extraHC    : 阵营色额外自发光乘子 (如 0.0，加到自发光而非 albedo 上)
    K_fresnel    : 随光滑度叠加的白色 F0 补偿系数，公式 (K_fresnel * spm.r)^2 (建议 0.2~0.25)
- 纯黑规范 & 无锯齿:
    dif.rgb == 0 且 spm.r == 0 时（钢板接缝/孔洞），无论 spm.g 或视角为何均严格纯黑；全流程避免 if/else 分段锯齿。
*/


// =========================================================================
// [模块 1] BaseColor：阵营色 (HC) 混合与 Gamma 2.0 近似
// =========================================================================

// 标准版：直接按 hcMask 混合阵营色并做 Gamma 2.0 (平方)
void pbrBaseColor(float3 difTex, float3 realHC, float hcMask)
{
    float3 c = difTex * lerp(float3(1.0, 1.0, 1.0), realHC, hcMask); // 按阵营遮罩把贴图底色染向玩家色 realHC，未遮罩处保持原色 1.0
    float3 out_baseColor = c * c;                                    // [OUT] 平方近似 sRGB -> 线性空间 (Gamma 2.0)，避免昂贵的 pow(c, 2.2)
}

// 可选改进版：平滑压制 DXT 压缩在 spm.b 产生的低值噪点 (无 if/else 分段锯齿)
void pbrBaseColor_SmoothHC(float3 difTex, float3 realHC, float hcMask, float hcThreshold)
{
    float w = saturate((hcMask - hcThreshold) / (1.0 - hcThreshold)); // 把低于 hcThreshold(如 0.125) 的压缩杂波平滑钳位到 0，消除阶跃锯齿
    float3 c = difTex * lerp(float3(1.0, 1.0, 1.0), realHC, w);       // 使用去噪后的权重混合玩家阵营色
    float3 out_baseColor = c * c;                                     // [OUT] 近似转换到线性空间基础色
}


// =========================================================================
// [模块 2] F0 计算（已定型：保留理想非金属 F0=0 + 非线性白光补偿）
// =========================================================================

// 理想非金属基础 F0=0，随光滑度叠加 (K_fresnel * spm.r)^2 白色补偿：
// - 钢板接缝/孔洞 (dif=0, spm.r=0) 严格归 0；光滑塑料 (spm.r=1, spm.g=0) 与黑亮面 (dif=0, spm.rg=1) 均保底有反射
void pbrF0_NonlinearBoost(float3 baseColor, float smoothness, float metalness, float K_fresnel)
{
    float f0Boost = K_fresnel * smoothness;                         // 光滑度越高白光补偿越强，spm.r=0 时归零以守住钢板接缝与孔洞纯黑
    f0Boost *= f0Boost;                                             // 平方使补偿呈非线性：半哑光几乎无感，spm.r=1 时达到 K_fresnel^2 (如 0.2^2=0.04)
    float3 out_f0 = saturate(baseColor * metalness + f0Boost.xxx);  // [OUT] 非金属基础为 0、金属继承 baseColor，再叠加白光补偿并钳位 <=1.0
}


// =========================================================================
// [模块 3] 角度映射、无分支反射向量与 Fresnel Mask
// =========================================================================

// 直射光 Fresnel 角度映射（修复 pow(1 - dotVL, 2) 在背光侧溢出到 4.0 的问题）
void pbrSin2Theta_VL(float dotVL)
{
    float out_sin2Theta = 0.5 - 0.5 * dotVL; // [OUT] 把 dot(V,L) 从 [-1,1] 线性映射到 [1,0]；三角恒等式上精确等于 sin^2(theta_VH)
}

// 环境光 / 天空盒 Fresnel 角度映射（用 0.5 - 0.5 * dot(V, R) 替代 1 - dotVN）
void pbrSin2Theta_VR(float dotVR)
{
    float out_sin2Theta = 0.5 - 0.5 * dotVR; // [OUT] 等价于 sin^2(theta_VN)=1-dotVN^2；相比 1-dotVN 掠射边缘斜率趋近 0 更柔和、直视暗部更窄
}

// 与上式完全等价的极速版（若外层已算出 dotVN = saturate(dot(V, N))，可省去 1 次 3D 点乘 dp3）
void pbrSin2Theta_VN(float dotVN)
{
    float out_sin2Theta = 1.0 - dotVN * dotVN; // [OUT] 几何上与 0.5 - 0.5*dot(V,R) 完全相等 (因 dot(V,R)=2*dotVN^2-1)，供天空盒与点光源复用
}

// 无分支反射向量计算：替代原版 (EYEtilt < 0) ? -V : R
void pbrReflectClamped(float3 V, float3 N, float dotVN)
{
    float3 out_R = 2.0 * dotVN * N - V; // [OUT] 展开 reflect(-V,N) 公式；因 dotVN 已 saturate>=0，背面法线自动平滑退化为 -V，无需 if 分支
}

// 推荐 Fresnel Mask：全连续平滑曲线（无 min 硬折痕，0 次 pow）
void pbrFresnelMask_Smooth(float3 f0, float sin2Theta, float gTermCap)
{
    float f = sin2Theta * sin2Theta;                            // 先平方得到 sin^4(theta)，收窄正对视角处的边缘光
    f *= f;                                                     // 再平方得到 sin^8(theta) 贴近 Schlick 5 次方（若低模玻璃边缘偏窄可删掉本行）
    f *= gTermCap;                                              // 乘粗糙度压制因子（如 spm.r^2）：越粗糙边缘越不泛白，spm.r=0 时严格归 0
    float3 out_fresnelMask = lerp(f0, float3(1.0, 1.0, 1.0), f); // [OUT] 正面取材质 F0，掠射边缘向白色 1.0 过渡
}

// 可选对比版 Fresnel Mask：保留 min 截断逻辑供效果对比
void pbrFresnelMask_Clamped(float3 f0, float sin2Theta, float gTermCap)
{
    float f = sin2Theta * sin2Theta;                            // 先平方得到 sin^4(theta)
    f *= f;                                                     // 再平方得到 sin^8(theta)
    f = min(f, gTermCap);                                       // 用 min 强行给边缘增亮封顶（注：达到上限处会形成略硬的折痕转折）
    float3 out_fresnelMask = lerp(f0, float3(1.0, 1.0, 1.0), f); // [OUT] 从正面 F0 向封顶后的边缘白光插值
}


// =========================================================================
// [模块 4] 高光分布（阳光：简化 GGX；点光源：还原自研 hp_specdist 最轻量式）
// =========================================================================

// [标准 N·H GGX 法线分布函数 D] 基于半程向量 H = normalize(L + V) 与 N·H
// 物理标准 Trowbridge-Reitz GGX（alpha = roughness^2，alpha^2 = roughness^4）；
// 若外部 K_specular 已吸收圆周率缩放，可省去分母中的 3.14159265
void specularGGX_NH(float3 N, float3 V, float3 L, float roughness)
{
    float3 H     = normalize(L + V);                 // 半程向量（光线与视线角平分线）
    float  NdotH = saturate(dot(N, H));              // 法线与半程向量夹角余弦，钳位到 [0,1]
    float  alpha = roughness * roughness;            // 美术感知粗糙度平方，转换为物理线性粗糙度 alpha
    float  alpha2 = alpha * alpha;                   // GGX 核心参数 alpha^2 (= roughness^4)
    float  denom = (NdotH * NdotH) * (alpha2 - 1.0) + 1.0; // GGX 分母展开形：N==H 时为 alpha2，垂直时为 1.0
    float  out_D = alpha2 / (3.14159265 * denom * denom); // [OUT] 标准归一化 N·H GGX NDF（含 1/PI；风格化调参时可去掉 3.14159265 交由 K_specular 控制）
}

// [完整标准 Cook-Torrance N·H GGX 镜面 BRDF] D * Vis * F（Height-Correlated Smith-GGX + Fresnel-Schlick）
// 最终直接光照镜面贡献 = out_specBRDF * lightColor * NdotL
void specularGGX_CookTorrance_NH(float3 N, float3 V, float3 L, float roughness, float3 f0)
{
    float3 H     = normalize(L + V);                 // 半程向量
    float  NdotH = saturate(dot(N, H));              // 法线与半程向量点乘
    float  NdotV = max(dot(N, V), 1e-4);             // 视线夹角余弦下限保护，避免几何项除零
    float  NdotL = saturate(dot(N, L));              // 入射光夹角余弦
    float  VdotH = saturate(dot(V, H));              // 视线与半程向量夹角余弦（供 Schlick Fresnel 使用）

    float  alpha  = roughness * roughness;           // 感知粗糙度 -> 线性粗糙度 alpha
    float  alpha2 = alpha * alpha;                   // alpha^2

    // 1. 法线分布函数 D_GGX
    float denom = (NdotH * NdotH) * (alpha2 - 1.0) + 1.0;
    float D     = alpha2 / (3.14159265 * denom * denom);

    // 2. 高度相关 Smith-GGX 可见性项 Vis = G / (4 * NdotV * NdotL)
    float lambdaV = NdotL * sqrt(NdotV * NdotV * (1.0 - alpha2) + alpha2);
    float lambdaL = NdotV * sqrt(NdotL * NdotL * (1.0 - alpha2) + alpha2);
    float Vis     = 0.5 / max(lambdaV + lambdaL, 1e-5);

    // 3. Fresnel-Schlick（手动 5 次方展开，避免 pow）
    float  f  = 1.0 - VdotH;
    float  f2 = f * f;
    float3 F  = f0 + (1.0 - f0) * (f2 * f2 * f);

    float3 out_specBRDF = (D * Vis) * F;             // [OUT] 完整 Cook-Torrance GGX 镜面 BRDF；乘以 lightColor * NdotL 即得最终高光辐射度
}

// [阳光主方案] 简化版 R·L GGX 高光分布：
// 直接用 R·L 近似半程角余弦，省去 normalize(L+V)；高光中心锐利且自带真实长尾（roughness=1 处恒为 1.0）
void specularReflectGGX(float3 R, float3 L, float roughness)
{
    float alpha = roughness * roughness;             // 把美术感知粗糙度平方，转换为物理/角度线性粗糙度 alpha
    float alpha2 = alpha * alpha;                    // GGX 核心公式需要 alpha^2 (即 roughness^4)，控制光斑中心锐度
    float cos2H = 0.5 + 0.5 * dot(R, L);             // 利用倍角公式 cos^2(theta_h)=(1+cos(2*theta_h))/2，直接由 R·L 算出半程角平方，省去求 H
    float denom = cos2H * (alpha2 - 1.0) + 1.0;      // GGX 标准分母展开形：对准光源(cos2H=1)时收缩为 alpha2，偏离时扩至 1.0，安全绝不为 0
    float out_spec = alpha2 / (denom * denom);       // [OUT] 略去 1/PI 常数由外部 K_specular 统一调节；R==L 时峰值为 1/alpha2
}

// [点光源轻量主方案] 还原自研 hp_specdist：
// 曲线在 0.0 (外边缘) 与 1.0 (正中心) 两端一阶导数均为 0，平滑渐近无硬截断感！
// 注：它与把 (1 - (1 - dot(R,L))/roughness^2)^2 / roughness 在数学上完全等价，但写成 glossiness 乘法更快更直观
void specularPointLight_HP(float3 R, float3 L, float glossiness)
{
    float cosRL = dot(R, L);                         // 反射向量 R 与光源向量 L 的夹角余弦，正中心为 1.0 且余弦顶峰斜率为 0
    float g2 = glossiness * glossiness;              // glossiness = 1/roughness 的平方：粗糙度越小，收窄高光张角越快
    float lobe = saturate((cosRL - 1.0) * g2 + 1.0); // 把 cosRL 顶峰抛物线按 g2 倍斜率线性映射回 [0, 1]，张角之外钳位归 0
    lobe *= lobe;                                    // 平方制造柔和拖尾：使外边缘 lobe=0 处斜率也恰好归 0，消除硬截止环
    float out_spec = lobe * glossiness;              // [OUT] 光斑面积随粗糙度减小而缩小时，乘 glossiness 维持视觉聚焦亮度 (roughness=1 时峰值 1.0)
}

// [点光源循环极致提速版] 把除法与平方提到点光源 for 循环外，循环内 0 次除法、仅 3~4 条 ALU：
// 循环外预计算: float glossiness = 1.0 / roughness; float g2 = glossiness * glossiness; float oneMinusG2 = 1.0 - g2;
void specularPointLight_HP_LoopFast(float3 R, float3 L, float g2, float oneMinusG2, float glossiness)
{
    float lobe = saturate(dot(R, L) * g2 + oneMinusG2); // 等价展开 (dot(R,L)-1)*g2 + 1，让硬件合并成单条 mad_sat 指令
    lobe *= lobe;                                       // 平方做出平滑渐近边缘拖尾
    float out_spec = lobe * glossiness;                 // [OUT] 聚焦增亮输出（实战中也可把 K_specular 预先乘进外层的 glossiness）
}

// [轻量有理长尾备选] 仅 1 次 rcp、无 saturate 分段边界、比 GGX 更柔和的宽高光备选
void specularDistribution_Rational(float3 R, float3 L, float roughness)
{
    float alpha = roughness * roughness;             // 感知粗糙度转角度粗糙度
    float d = 1.0 - dot(R, L) + alpha;               // 偏移距离分母：因 alpha >= MinRoughness^2 > 0，分母恒大于 0 永不除零
    float out_spec = alpha / (d * d);                // [OUT] R==L 时峰值为 1/alpha（比 GGX 的 1/alpha2 温和），自带自然长尾
}


// =========================================================================
// [模块 5] 完整组装草稿（直接叠加无能量守恒：阳光 GGX + 点光源 hp_specdist + 传统对照）
// =========================================================================

// 风格化直接叠加 PBR 主草稿（对接 CORONA.FX 的 7 个外部可调参数，无任何 (1 - Fresnel) 扣减）
void sketchPBR(
    float3 difTex, float3 spmTex, float3 realHC,
    float3 N, float3 V, float3 Lsun,
    float3 sunColor, float3 irradiColor, float3 skyboxColor,
    float MinRoughness,
    float K_diffuse, float K_specular,
    float K_ambient, float K_skybox,
    float K_extraHC, float K_fresnel)
{
    // 1. BaseColor + Gamma 2.0（可选改为 pbrBaseColor_SmoothHC 去噪）
    float3 baseMix = difTex * lerp(float3(1.0, 1.0, 1.0), realHC, spmTex.b); // 按 spm.b 浓度混合阵营色，非阵营区域保持贴图原色
    float3 out_baseColor = baseMix * baseMix;                                 // [OUT] 平方转换到线性亮度空间 (Gamma 2.0)

    // 2. 材质通道解包
    float  s = spmTex.r;                                                      // 光滑度 0..1 (0=最粗糙, 1=最光滑)
    float  s2 = s * s;                                                        // 光滑度平方：用于边缘压制与非线性 F0 补偿
    float  out_roughness = lerp(1.0, MinRoughness, s);                        // [OUT] 感知粗糙度线性插值，有 MinRoughness 兜底确保严格 > 0
    float  metalness = spmTex.g;                                              // 金属度 0..1
    float3 out_diffuseColor = lerp(out_baseColor, float3(0.0, 0.0, 0.0), metalness); // [OUT] 纯金属无漫反射；随金属度线性归零
    float  out_gTermCap = s2;                                                 // [OUT] 粗糙边缘压制因子：spm.r=0 时严格归 0 守住黑缝，spm.r=1 时为 1

    // 3. F0 计算（非线性白光补偿 (K_fresnel * spm.r)^2）
    float  f0Boost = K_fresnel * s;                                           // 按光滑度缩放白光补偿强度，最粗糙表面 (s=0) 无补偿
    f0Boost *= f0Boost;                                                       // 平方使滑条手感更顺滑，并让半哑光面维持较低 F0
    float3 out_f0 = saturate(out_baseColor * metalness + f0Boost.xxx);        // [OUT] 金属继承 baseColor、非金属基数为 0，统一加上白光补偿并限制 <=1

    // 4. 视线、反射向量与环境光 Fresnel（0.5 - 0.5 * dot(V, R)，供天空盒 + 点光源循环复用）
    float  dotVN = saturate(dot(V, N));                                       // 视角法线余弦钳位 >=0，避免背面产生负反射与额外分支
    float3 out_R = 2.0 * dotVN * N - V;                                       // [OUT] 钳位后的视线反射向量，dotVN=0 时自然退化为 -V
    float  sin2Theta_env = 0.5 - 0.5 * dot(V, out_R);                         // 反射角映射 (等价 1-dotVN^2，实装时可直接用 1-dotVN*dotVN 省 1 次 dp3)
    float  f_env = sin2Theta_env * sin2Theta_env;                             // 升至 4 次方让直视区保持干净，掠射角柔和过渡
    f_env *= f_env;                                                           // 升至 8 次方贴近 Schlick 五次方曲线（若嫌边缘光太窄可删本行）
    f_env *= out_gTermCap;                                                    // 用粗糙度因子压制哑光/黑缝边缘泛白
    float3 out_fresnelMask_env = lerp(out_f0, float3(1.0, 1.0, 1.0), f_env);  // [OUT] 环境天空盒与点光源循环共用的 Fresnel 乘子

    // 5. 环境光直接叠加（不扣除 Fresnel，漫反射与天空盒反射直观相加）
    float3 out_ambientALL = irradiColor * out_diffuseColor * K_ambient        // 非金属环境漫反射部分
                          + skyboxColor * out_fresnelMask_env * K_skybox;     // [OUT] 直接叠加天空盒镜面反射部分

    // 6. 阳光 Fresnel (使用 dot(V, Lsun)) 与简化 GGX 高光
    float  sin2Theta_sun = 0.5 - 0.5 * dot(V, Lsun);                          // 半角 sin^2(theta_VH)，把 [-1,1] 安全映射到 [1,0] 防止背光溢出
    float  f_sun = sin2Theta_sun * sin2Theta_sun;                             // 4 次方收窄正面 Fresnel 增亮区
    f_sun *= f_sun;                                                           // 8 次方逼近 Schlick 曲线
    f_sun *= out_gTermCap;                                                    // 粗糙度压制阳光掠射边缘泛白
    float3 out_fresnelMask_sun = lerp(out_f0, float3(1.0, 1.0, 1.0), f_sun);  // [OUT] 阳光专用的 Fresnel 乘子

    float  alpha = out_roughness * out_roughness;                             // 感知粗糙度转角度粗糙度
    float  alpha2 = alpha * alpha;                                            // GGX 所需 alpha^2
    float  cos2H = 0.5 + 0.5 * dot(out_R, Lsun);                              // 用 R·L 近似半程角 cos^2(theta_h)，免去计算 H 向量
    float  denom = cos2H * (alpha2 - 1.0) + 1.0;                              // GGX 分母展开项，安全恒正
    float  out_sunSpec = (alpha2 / (denom * denom)) * K_specular;             // [OUT] 阳光 GGX 高光亮度乘以外部高光强度系数

    float  dotNL = saturate(dot(N, Lsun));                                    // Lambert 兰伯特受光余弦，直接同步控制高光在明暗交界处平滑归零
    float3 out_sunALL = (out_diffuseColor * K_diffuse                         // 阳光漫反射直接乘系数，无需被 Fresnel 扣除
                      +  out_sunSpec * out_fresnelMask_sun)                   // 直接叠加经 Fresnel 调制的 GGX 高光
                      * sunColor * dotNL;                                     // [OUT] 统一乘以阳光颜色与 Lambert 衰减得到阳光总光照

    // 7. 阵营色额外自发光与最终合并
    float3 out_extraHC_glow = realHC * (spmTex.b * K_extraHC);                // [OUT] 阵营色按遮罩浓度做额外自发光 (不污染漫反射底色)
    float3 out_color = out_ambientALL + out_sunALL + out_extraHC_glow;        // [OUT] 直接叠加环境、阳光与额外阵营辉光 (后续再接点光源/阴影/云/迷雾)
}

// [点光源轻量模块草稿] 展示循环外预提 + 循环内零除法 hp_specdist + 复用天空盒 fresnelMask_env
void sketchPointLight(
    float3 diffuseColor, float3 fresnelMask_env, float3 R, float3 N,
    float roughness, float3 PLpos, float PLrangeMAX, float PLcore, float3 PLcolor,
    float K_diffuse, float K_specular)
{
    // 循环外仅算一次（对同一像素的所有点光源复用）：
    float glossiness = 1.0 / roughness;                                       // 把粗糙度倒数为光滑锐度，提到循环外避免每次迭代做除法
    float g2 = glossiness * glossiness;                                       // 提前平方得到张角收窄斜率
    float oneMinusG2 = 1.0 - g2;                                              // 提前展开常数项，使循环内变为纯 mad_sat 乘加

    // 单次点光源循环体内：
    float3 PLrelative = PLpos / PLrangeMAX;                                   // 把相对位置缩放到照射半径空间，边界处模长恰好为 1 便于判断剔除
    float  PLdist = length(PLrelative);                                       // 归一化距离 [0..1]，大于 1 说明在半径外可直接 continue 跳过
    float3 PLL = PLrelative / PLdist;                                         // 正确归一化为单位光线向量 (修复原代码误用 PLpos/PLdist 导致长度未归一的问题)
    float  PLtilt = saturate(dot(PLL, N));                                    // Lambert 受光因子，<=0 时直接跳过以节省后续算力

    float  lobe = saturate(dot(R, PLL) * g2 + oneMinusG2);                    // 展开版 hp_specdist：3 条指令即可完成点光源高光分布裁剪
    lobe *= lobe;                                                             // 平方在 0 边缘形成零斜率柔和拖尾
    float  out_plSpec = lobe * glossiness * K_specular;                       // [OUT] 点光源高光亮度 (乘以统一风格高光系数)

    float  decay = saturate(PLcore / PLdist - PLcore * PLdist);               // 游戏自定义近亮远衰曲线，在半径边界 PLdist=1 处自然归 0
    float3 out_thisPL = (diffuseColor * K_diffuse                             // 点光源漫反射（不扣 Fresnel）
                      +  out_plSpec * fresnelMask_env)                        // 复用天空盒算好的视角 Fresnel 乘子，不重复算点光源 Fresnel
                      * (PLcolor * PLtilt * decay);                           // [OUT] 乘以点光源颜色、受光角衰减与距离衰减
}

// 补齐原 vanillaShading：传统 Blinn-Phong 风格（非 PBR）对比参考草稿
// - 阳光高光无 Fresnel 效应，亮度按 spmTex.r^2 缩放
// - 粗糙度随 spmTex.r 非线性缩放（使用 spmTex.r^2）
// - 环境天空盒带有 f0 = 0 的弱 Fresnel 反射，亮度按 spmTex.r^3 缩放
void vanillaShading(
    float3 difTex, float3 spmTex, float3 realHC,
    float3 N, float3 V, float3 R, float3 L,
    float3 sunColor, float3 ambientColor, float3 skyboxColor, float minRoughness)
{
    float3 baseMix = difTex * lerp(float3(1.0, 1.0, 1.0), realHC, spmTex.b); // 按阵营遮罩染色
    float3 baseColor = baseMix * baseMix;                                     // 平方近似 Gamma 2.0 线性化
    float  s  = spmTex.r;                                                     // 取出光滑度通道
    float  s2 = s * s;                                                        // 光滑度平方：同时用于非线性粗糙度与阳光高光亮度
    float  s3 = s2 * s;                                                       // 光滑度立方：用于更激进压低粗糙面的天空盒反光
    float  roughness = lerp(1.0, minRoughness, s2);                           // 非线性插值得到粗糙度

    float  dotNL = saturate(dot(N, L));                                       // 阳光 Lambert 受光因子
    float  glossiness = 1.0 / roughness;                                      // 粗糙度倒数为光滑锐度
    float  g2 = glossiness * glossiness;                                      // 张角收缩系数
    float  lobe = saturate((dot(R, L) - 1.0) * g2 + 1.0);                     // hp_specdist 映射出高光张角
    lobe *= lobe;                                                             // 平方产生零斜率柔和边缘
    float  out_sunSpec = (lobe * glossiness) * s2;                            // [OUT] 传统高光无 Fresnel，亮度额外按 spm.r^2 衰减

    float  dotVN = saturate(dot(V, N));                                       // 视角法线余弦
    float  envF  = 1.0 - dotVN * dotVN;                                       // sin^2(theta_VN)，用于边缘反射强度
    envF *= envF;                                                             // 弱 Fresnel (f0=0, sin^4(theta))
    float3 out_envSpec = skyboxColor * (envF * s3);                           // [OUT] 环境天空盒反射按 spm.r^3 缩放

    float3 diffuse = baseColor * (ambientColor + sunColor * dotNL);           // 传统漫反射直接叠加环境色与阳光
    float3 out_color = diffuse + sunColor * (dotNL * out_sunSpec) + out_envSpec; // [OUT] 传统着色总输出
}


// =========================================================================
// [模块 6] 动态云层反射 (取代原 hp_dynamic_cloud_reflection，兼顾光学对齐与天空盒粗糙模糊)
// =========================================================================

/*
光学对齐证明 (由 COMMON.FXH 第 512-516 行 getCloudUV 推导):
- 引擎云影坐标: getCloudUV(W) = W.xy * M_xy - W.z * M_zw + CurrentOffsetUV
  其中 M_xy = Cloud.WorldPositionMultiplier_XYZZ.xy，M_zw = Cloud.WorldPositionMultiplier_XYZZ.zw。
  因为阳光方向上所有点的云影完全相同，引擎必定满足 M_zw = M_xy * (Lsun.xy / Lsun.z)。
- 沿反射向量 R 前进任意距离 t 到达云层点 P = W + t * R，代入上式做线性展开:
  getCloudUV(W + t * R)
    = (W.xy * M_xy - W.z * M_zw + CurrentOffsetUV) + t * (R.xy * M_xy - R.z * M_zw)
    = pixelcloudUV + t * (R.xy * M_xy - R.z * M_zw)
- 关键结论:
  1) 当反射光正好指向太阳 (R == Lsun) 时，R.xy * M_xy - R.z * M_zw 恒等于 (0, 0)！
     因此无论云层距离取固定高度平面 (t = H / R.z) 还是固定半径穹顶 (t = 2048，零除法！)，
     在阳光高光光斑处都会 100% 严格对齐 pixelcloudUV，与阳光直射受到的云影明暗完全一致，
     且 PS 内完全不需要 WorldP 或 CurrentOffsetUV！
  2) 注意需核实引擎是否把 Cloud (c117) 绑定到 PS 寄存器；若仅 VS 可见，可从 VS 传出，
     或直接采用不依赖 c117 的方案 3 (cloudReflect_SunAlignedSafe)。
- tex2Dgrad vs tex2Dlod 粗糙度模糊控制:
  - tex2Dgrad(s, uv, float2(grad, 0), float2(0, grad)) 直接用归一化 UV 步长控制滤波核大小，
    因此 64^2 / 256^2 / 1024^2 不同分辨率云贴图在相同粗糙度下角模糊完全一致，不会随贴图尺寸漂移。
  - 使用 blur = 1.0 - smoothness 可保证最光滑镜面 (spm.r=1) 精确落在 Mip 0（最清晰），
    而若改用 roughness^2 在 MinRoughness=0.25 时也会保留微弱预模糊。
  - 实战植入时建议把 COMMON.FXH 第 284 行 CloudTextureSampler 的 MipFilter 从 1(点采样) 改为 2(线性)，
    避免随粗糙度变化时 Mip 层级产生阶跃跳变。
*/

// [方案 1：严格水平云层交点] 与真实高度 H 云平面求交，并用 minRz 防止地平线 R.z≈0 除零与纹理缓存抖动
void cloudReflect_ExactPlane(
    sampler2D cloudSampler, float2 pixelcloudUV, float3 R,
    float4 cloudMultXYZZ, float cloudHeight, float minRz,
    float smoothness, float maxBlurUV)
{
    float4 proj = R.xyzz * cloudMultXYZZ;                                     // 用引擎云缩放矩阵把方向向量 R 投影到云 UV 增量空间
    float2 dUV = proj.xy - proj.zw;                                           // 扣除阳光斜率偏移 (R.xy*M_xy - R.z*M_zw)，R==Lsun 时恒为 0
    float  rayT = cloudHeight / max(R.z, minRz);                              // 射线打到云高度的传播距离 t；minRz(如 0.15) 防止 R.z<=0 除零与 NaN 爆炸
    float2 cloudUV = pixelcloudUV + dUV * rayT;                               // 像素云 UV 加上平面交点偏移，得到光学精确的云反射采样坐标
    float  blur = 1.0 - smoothness;                                           // 用 (1 - spm.r) 作为模糊权重，保证 spm.r=1 最光滑金属直达清晰 Mip 0
    float  grad = blur * blur * maxBlurUV;                                    // 平方拉大高光滑度区与粗糙区的模糊层次，maxBlurUV(如 0.12) 控制最大 Mip 跨度
    float3 cloudColor = tex2Dgrad(cloudSampler, cloudUV, float2(grad, 0.0), float2(0.0, grad)).rgb; // 以分辨率无关的 UV 梯度采样各向同性模糊云图
    float3 skyMult = lerp(float3(1.0, 1.0, 1.0), cloudColor, saturate(R.z));  // 仅上半球 (R.z>0) 叠加云影，朝地面的反射平滑淡出回纯白 1.0
    float3 out_cloudRef = skyMult * skyMult;                                  // [OUT] 平方近似 Gamma 2.0 转回线性亮度空间，匹配阳光云影乘法
}

// [方案 2：固定半径天穹投影 (最推荐，零除法 + 100% 光学对齐)]
// 把无限平面替换为半径 cloudDist (如 2048) 的大天穹：在 R==Lsun 处仍严格归零对齐阳光云影，且彻底消除 R.z 除法
void cloudReflect_ExactDome(
    sampler2D cloudSampler, float2 pixelcloudUV, float3 R,
    float4 cloudMultXYZZ, float cloudDist,
    float smoothness, float maxBlurUV)
{
    float4 proj = R.xyzz * cloudMultXYZZ;                                     // 将单位反射向量 R 乘以引擎云缩放因子，自动适配每张地图的云尺寸
    float2 dUV = proj.xy - proj.zw;                                           // 计算单位步长上的云 UV 偏移，R==Lsun 时精确抵消为 (0,0)
    float2 cloudUV = pixelcloudUV + dUV * cloudDist;                          // 沿 R 延申固定天穹距离 cloudDist (如 2048)，有界平滑且零除法
    float  blur = 1.0 - smoothness;                                           // 反转光滑度，使镜面 spm.r=1 对应 zero blur
    float  grad = blur * blur * maxBlurUV;                                    // 非线性放大粗糙表面所需的滤镜足迹，模拟天穹粗糙模糊
    float3 cloudColor = tex2Dgrad(cloudSampler, cloudUV, float2(grad, 0.0), float2(0.0, grad)).rgb; // 显式 UV 梯度采样，保证不同贴图分辨率下模糊度一致
    float3 skyMult = lerp(float3(1.0, 1.0, 1.0), cloudColor, saturate(R.z));  // 地平线以下反射不显示云层，靠 saturate(R.z) 平滑过渡到 1.0
    float3 out_cloudRef = skyMult * skyMult;                                  // [OUT] 线性化云反射乘子，用于直接调制天空盒亮度
}

// [方案 3：不依赖 c117 的阳光对齐安全版] 适合 PS 未绑定 Cloud(c117) 或需手动控制反射尺度时使用
// 从不除以 R.z；若把 sunSlope = Lsun.xy / Lsun.z 提到 VS 预计算传入，PS 内可做到 0 次除法
void cloudReflect_SunAlignedSafe(
    sampler2D cloudSampler, float2 pixelcloudUV, float3 R, float3 Lsun,
    float cloudScale, float smoothness, float maxBlurUV)
{
    float2 sunSlope = Lsun.xy / Lsun.z;                                       // 求阳光水平投影斜率 (每帧恒定，实战可移到 VS 预计算传入以实现 PS 零除法)
    float2 uvBias = R.xy - R.z * sunSlope;                                    // 仅用乘法构造斜率差，R==Lsun 时严格归 0 且 R.z≈0 处绝不发散
    float2 cloudUV = pixelcloudUV + uvBias * cloudScale;                      // 乘以统一视角偏移尺度 (与旧版在 R.z=1 处等价，建议 1.0~2.0)
    float  blur = 1.0 - smoothness;                                           // 反转光滑度计算模糊权重
    float  grad = blur * blur * maxBlurUV;                                    // 二次方映射滤镜梯度足迹
    float3 cloudColor = tex2Dgrad(cloudSampler, cloudUV, float2(grad, 0.0), float2(0.0, grad)).rgb; // 用 tex2Dgrad 按实际 UV 跨度统一控制云图模糊
    float3 skyMult = lerp(float3(1.0, 1.0, 1.0), cloudColor, saturate(R.z));  // 上半球渐变混入云影，下半球平滑退回 1.0
    float3 out_cloudRef = skyMult * skyMult;                                  // [OUT] 平方转回线性光空间
}

// [方案 4：极致轻量动态穹顶版 (非严格阳光对齐，仅随视角与法线转动)]
// 忽略 Lsun 对齐偏移，直接用 R.xy 偏移采样 + tex2Dlod，ALU 最省，适合中画质或大量单位场景
void cloudReflect_SimpleFast(
    sampler2D cloudSampler, float2 pixelcloudUV, float3 R,
    float cloudScale, float roughness, float maxCloudLOD)
{
    float2 cloudUV = pixelcloudUV + R.xy * cloudScale;                        // 直接用单位向量 R.xy [-1..1] 偏移采样云图，随视角和法线平滑流动且永不除零
    float  cloudLOD = roughness * maxCloudLOD;                                // 感知粗糙度直接线性映射 Mip 层级 (若改 tex2Dgrad 可换为 grad=blur*blur*maxBlurUV)
    float3 cloudColor = tex2Dlod(cloudSampler, float4(cloudUV, 0.0, cloudLOD)).rgb; // 显式 Mip 采样 (换用分辨率无关模糊时可改为 tex2Dgrad)
    float3 skyMult = lerp(float3(1.0, 1.0, 1.0), cloudColor, saturate(R.z));  // 仅在上半球生效，近地平线平滑归 1.0
    float3 out_cloudRef = skyMult * skyMult;                                  // [OUT] 线性化云反射乘子
}




// vertex shader stuff ==================

float3 QuaternionRotation(float4 q, float3 block) 
{
	float4 a
	= q.wwwx * block.xyzx + q.yzxy * block.zxyy;
	a.w = -a.w;
	a -= q.zxyz * block.yzxz;
    float3 finalvector 
    = q.www * a.xyz - q.xyz * a.www + q.yzx * a.zxy - q.zxy * a.yzx;
	return finalvector;
}; 

float3x3 QuaternionToMatrix(float4 q)
{
    float xx = q.x * q.x,  yy = q.y * q.y,  zz = q.z * q.z;
    float xy = q.x * q.y,  xz = q.x * q.z,  yz = q.y * q.z;
    float wx = q.w * q.x,  wy = q.w * q.y,  wz = q.w * q.z;
    // Transposed layout to match row-vector convention, 
    return float3x3(
        1 - 2*(yy + zz),   2*(xy + wz),      2*(xz - wy),
            2*(xy - wz),   1 - 2*(xx + zz),  2*(yz + wx),
            2*(xz + wy),   2*(yz - wx),      1 - 2*(xx + yy)
    );
}
/*
mul(v, M)  // dot v with each COLUMN of M , produces row vector (RA3)
mul(M, v)  // dot v with each ROW of M , produces column vector (modern)
*/






// ComputeNTB - Pixel shader tangent frame from screen-space derivatives
// Compatible with Shader Model 3.0
// Approximately correct, optimized for GPU real-time rendering.
// P  = interpolated world-space pos
// uv = interpolated texture coordinates
float3x3 ComputeTangentSpaceFacet(float3 P, float2 uv)
{
    float3 dPdx = ddx(P);
    float3 dPdy = ddy(P);
    float2 dUdx = ddx(uv);
    float2 dUdy = ddy(uv);

    float3 N = normalize(cross(dPdx, dPdy));

    float  det  = dUdx.x * dUdy.y - dUdx.y * dUdy.x;
    float  flip = sign(det);

    float3 T = normalize(dPdx * dUdy.y - dPdy * dUdx.y) * flip;
    float3 B = normalize(dPdy * dUdx.x - dPdx * dUdy.x) * flip;

    return float3x3(T, B, N);
}
/*
Facet normal — cross order for DirectX left-handed convention.
Backfaces: N will point inward, but without SV_IsFrontFace in SM3
there's nothing cheap we can do. Single-sided meshes are unaffected.
        
Tangent and binormal — same Jacobian inversion as the full version,
but we skip dividing by det and normalize instead.
This loses UV scale info (like the reference) but avoids a division
and is stable without a det==0 guard (normalize handles near-zero).
flip = sign(det) preserves UV mirror handedness at near-zero cost.
*/


// 8 pixel alpha dither
void dither4x2clip(float2 vpos, float alpha)
{
    float2 block = frac(vpos * float2(0.25, 0.5)) * float2(4, 2);
    int rowindex = floor(block.x) ;
    const float4 row0 = {1, 5, 3, 7};
    const float4 row1 = {6, 2, 8, 4};
    // the number in array is retained pixel count in the block 
    float rank = (block.y < 0.5) ? row0[rowindex] : row1[rowindex];
    float scaledalpha = alpha * 8 + 0.5 ; // 0 - 1 to  0.5 - 8.5
    clip( scaledalpha - rank);
}

void dither8clip(float2 vpos, float alpha)
{
    float2 block = frac(vpos / float2(4, 2)) * float2(4, 8);
    // start all (0,0) end: from (3, 1) to ( 0.75, 0.5) to (3, 4)
    int rowindex = round(block.x + block.y) ; // 0 - 7
    const float row[8] = {6, 2, 8, 4,   1, 5, 3, 7};
    float scaledalpha = alpha * 8 + 0.5 ; // 0 - 1 to  0.5 - 8.5
    clip( scaledalpha - row[rowindex]);
}
