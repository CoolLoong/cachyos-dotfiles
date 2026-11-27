import importlib.util
import os
from pathlib import Path
import stat
import tempfile
import time
from unittest.mock import patch


def write_script(path: Path, code: str):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(code)
    path.chmod(path.stat().st_mode | stat.S_IXUSR)


with tempfile.TemporaryDirectory() as directory:
    root = Path(directory)
    environment = {
        'HOME': str(root),
        'XDG_CONFIG_HOME': str(root / 'config'),
        'XDG_STATE_HOME': str(root / 'state'),
        'XDG_DATA_HOME': str(root / 'data'),
    }
    with patch.dict(os.environ, environment, clear=False):
        os.environ.pop('NOCTALIA_PATCHES_PREFIX', None)
        spec = importlib.util.spec_from_file_location('patch_control', Path(__file__).resolve().parents[1] / 'control.py')
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)

        original = root / 'config/noctalia'
        original.mkdir(parents=True)
        (original / 'config.toml').write_text('[theme]\nmode = "dark"\n')
        official_state = root / 'state/noctalia'
        official_state.mkdir(parents=True)
        (official_state / 'settings.toml').write_text('config_version = 15\n')
        module.initialize()
        copied = module.CONFIG_ROOT / 'noctalia/config.toml'
        assert copied.read_text() == (original / 'config.toml').read_text()
        copied.write_text('[theme]\nmode = "light"\n')
        module.initialize()
        assert 'light' in copied.read_text()
        assert 'dark' in (original / 'config.toml').read_text()

        niri = root / 'config/niri/config.kdl'
        niri.parent.mkdir()
        before = 'input { keyboard { numlock; }; }\n\n    spawn-at-startup "noctalia"\n'
        niri.write_text(before)
        with patch.object(module, 'run'):
            module.change_autostart(True)
            assert module.AUTOSTART in niri.read_text()
            module.change_autostart(True)
            module.change_autostart(False)
        assert niri.read_text() == before

        sys_prefix = root / 'sys-prefix'
        user_prefix = root / 'user-prefix'
        official_bin = root / 'usr/bin/noctalia'
        official_assets = root / 'usr/share/noctalia/assets'
        official_assets.mkdir(parents=True)
        write_script(official_bin, '#!/bin/sh\nexit 0\n')
        write_script(sys_prefix / 'bin/noctalia', '#!/bin/sh\nexit 127\n')

        module.SYSTEM_PREFIX = sys_prefix
        module.USER_PREFIX = user_prefix
        module.OFFICIAL = official_bin
        module.OFFICIAL_ASSETS = official_assets

        exe, assets, fallback = module.resolve_runtime()
        assert exe == official_bin
        assert assets == official_assets
        assert fallback is True

        write_script(sys_prefix / 'bin/noctalia', '#!/bin/sh\nexit 0\n')
        exe, assets, fallback = module.resolve_runtime()
        assert exe == sys_prefix / 'bin/noctalia'
        assert fallback is False

        time.sleep(0.02)
        write_script(user_prefix / 'bin/noctalia', '#!/bin/sh\nexit 0\n')
        exe, assets, fallback = module.resolve_runtime()
        assert exe == user_prefix / 'bin/noctalia'
        assert fallback is False

        env = module.patched_environment(assets)
        assert env['NOCTALIA_APP_ASSETS_DIR'] == str(user_prefix / 'share/noctalia/assets')
        assert env['NOCTALIA_LIBRARY_ASSETS_DIR'] == str(user_prefix / 'share/noctalia/assets')

        print('独立配置复制、自启动切换、断库自动回退与双前缀优选测试通过')
