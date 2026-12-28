wd = 'C:\Users\28624\sdr_work\rrc_lab';
addpath('D:\Program Files\desktopSDR_supportFiles_v2_0__2021a\rtlsdr_book_library');
cd(wd); fs = 100e6; R = 10; NL = char(10);

% 1) reconnect Delay -> scope in2 in case3 (cosmetic, dangling wire fix)
load_system(fullfile(wd,'RRC_case3.slx'));
sc = ''; blks = find_system('RRC_case3','SearchDepth',1,'Type','Block');
for i=1:numel(blks), if strcmp(get_param(blks{i},'BlockType'),'Scope'), sc = blks{i}; end, end
scp = get_param(sc,'PortHandles');
ln = get_param(scp.Inport(2),'Line');
if ln == 0
    dp = get_param(sc,'PortHandles');
    dl = get_param([char('RRC_case3') '/Delay'],'PortHandles');
    add_line('RRC_case3', dl.Outport(1), dp.Inport(2), 'autorouting','on');
    save_system('RRC_case3');
    fprintf('case3 scope in2 reconnected\n');
else
    fprintf('case3 scope in2 already connected\n');
end
close_system('RRC_case3', 0);

% 2) model diagrams
load_system(fullfile(wd,'RRC_case3.slx'));
print('-sRRC_case3','-dpng','-r150',fullfile(wd,'model_case3.png'));
close_system('RRC_case3',0);
load_system(fullfile(wd,'BER_case1.slx'));
print('-sBER_case1','-dpng','-r150',fullfile(wd,'model_ber.png'));

% 3) A-point average power per case (2*mean(I^2), steady part)
for c=1:3
    L = load(fullfile(wd, sprintf('obs%d.mat',c)));
    a = reshape(squeeze(L.A_I),[],1);
    a = a(round(numel(a)/5):end);          % skip transient
    pa = 2*mean(a.^2);
    fprintf('PA case%d = %.6g W\n', c, pa);
    assignin('base', sprintf('PA%d',c), pa);
end
fprintf('PATCH_PREP_DONE\n');
