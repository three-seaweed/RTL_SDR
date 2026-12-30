function bits = qpsk_rt_refbits(cnt, prm)
%QPSK_RT_REFBITS 重建一帧参考报文的 ASCII 比特流（7 bit、MSB 在前，列向量）
%   编号自 cnt 起逐条 +1（模 10^digitW），每条 = 口令 + 空格 + 编号 + 换行
nMsg = prm.nMsg;  dW = prm.digitW;
nums = mod(cnt + (0:nMsg-1), 10^dW);
fmt = sprintf('%%0%dd\\n', dW);                          % 如 '%03d\n'
digStr = reshape(sprintf(fmt, nums), dW+1, nMsg);         % (dW+1)×nMsg，每列 "编号\n"
refText = reshape([repmat([prm.msg ' '], nMsg, 1).'; digStr], 1, []);   % 每列一条：口令+空格 / 编号+换行
persistent LUT                                     % 0..127 → 7 bit（MSB 在前）查找表，避免每帧调 de2bi
if isempty(LUT), LUT = de2bi(0:127, 7, 'left-msb'); end
bits = reshape(LUT(double(refText) + 1, :).', [], 1);
end
