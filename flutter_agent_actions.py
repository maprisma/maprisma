"""Reviewed agent lifecycle actions; no command, argv or URL accepted from UI data."""
from __future__ import annotations

from dataclasses import dataclass
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
import tomllib
import uuid

import agents
import ai_core
import first_agent
import harnesses
import install_recipes
import settings_schema

TTL = 300


@dataclass
class Plan:
    public: dict
    argv: list[str]
    step: install_recipes.Step | None = None
    binding: tuple = ()

    def signature(self):
        return json.dumps([self.public, self.argv, self.step.run if self.step else None, self.binding], sort_keys=True)


def _pacman_has(name: str) -> bool:
    """Consult the local sync databases without refreshing them."""
    try:
        return subprocess.run(['/usr/bin/pacman', '-Si', '--', name], timeout=2,
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        return False


def _maintenance(agent, harness, repair):
    """Mirror the Linux core for the installation types recognized by agents.py."""
    manual = install_recipes.Step('manual', note='Use the original installer or package manager to repair or update this agent.')
    conflict = install_recipes.Step('manual', note='This agent has multiple installations. Check the active program first.')
    command, version = agent.command, agent.version

    def fingerprint(path):
        stat = path.stat()
        return str(path), stat.st_dev, stat.st_ino, stat.st_ctime_ns, stat.st_size

    def reviewed(argv, target, binary):
        binding = fingerprint(target), fingerprint(Path(binary)) if binary else None
        return install_recipes.Step('maintenance', [shlex.join(argv)], [argv]), binding

    try:
        if agent.source == 'own' and not repair and version:
            program = agents.real_program(command)
            own = Path.home() / '.local/bin' / command
            if program != str(own):
                return (conflict if program else manual), ()
            updater = install_recipes._plain(harness.self_update)
            target = Path.home() / '.local/share' / command / 'versions' / version
            if updater and updater[0] == command and own.resolve(strict=True) == target:
                return reviewed([str(own), *updater[1:]], target, program)
            return manual, ()
        if agent.source != 'mise' or not version or not shutil.which('mise'):
            return manual, ()
        specs = [way.spec for way in harness.install if way.kind == 'mise']
        if len(specs) != 1 or not install_recipes._plain(['mise', specs[0]]) or specs[0].startswith('-'):
            return manual, ()
        spec = specs[0]
        config = Path(os.environ.get('MISE_CONFIG_DIR', ''))
        if not config.is_absolute():
            xdg = Path(os.environ.get('XDG_CONFIG_HOME', ''))
            config = (xdg if xdg.is_absolute() else Path.home() / '.config') / 'mise'
        data = tomllib.loads(agents.read_capped(config / 'config.toml', 1024 * 1024) or '')
        tools = data.get('tools')
        request = tools.get(spec) if isinstance(tools, dict) else None
        if request != 'latest' and not (repair and request == version):
            return manual, ()
        names = agents.install_dir_candidates(spec)
        if not names:
            return manual, ()
        local = agents._mise_data(os.environ) / 'installs'
        # The Python inventory only detects its default local mise folder.
        if local != agents.MISE_DIR / 'installs' or re.search(r'[\x00-\x1f\x7f:]', str(local)):
            return manual, ()
        settings = data.get('settings')
        shared = settings.get('shared_install_dirs') if isinstance(settings, dict) else None
        roots = {local}
        if isinstance(shared, list):
            roots.update(Path(p) for p in shared[:32] if isinstance(p, str) and len(p) < 4096
                         and p.startswith('/') and '..' not in Path(p).parts and not re.search(r'[\x00-\x1f\x7f:]', p))
        matches = [root for root in roots if (root / names[0]).is_dir()]
        if len(matches) != 1:
            return (conflict if matches else manual), ()
        root = matches[0]
        target = root / names[0] / version
        program = agents.real_program(command, specs)
        if program and not Path(program).resolve(strict=True).is_relative_to(target):
            return conflict, ()
        if (not program and not repair) or target.resolve(strict=True) != target:
            return manual, ()
        for path in (root, target.parent, target):
            stat = path.lstat()
            if stat.st_uid != os.getuid() or stat.st_mode & 0o022:
                return manual, ()
        argv = [] if repair else ['env', 'MISE_USE_VERSIONS_HOST=0']
        argv += ['mise', '--yes']
        if repair or root != local:
            argv += ['install'] + (['--force'] if repair else [])
            if root != local:
                argv += ['--shared', str(root)]
            argv += [f'{spec}@{version if repair else "latest"}']
        else:
            argv += ['upgrade', '--global', spec]
        return reviewed(argv, target, program)
    except (OSError, ValueError):
        return manual, ()


def resolve(params: dict) -> Plan:
    if (set(params) - {'command', 'action', 'login', 'kind'} or not {'command', 'action'} <= set(params)
            or not isinstance(params['command'], str) or not isinstance(params['action'], str)):
        raise ValueError('Invalid agent action')
    kind = params.get('kind','agent')
    if kind != 'agent':
        if kind != 'tool' or params['command'] != 'node' or params['action'] != 'install' or 'login' in params:
            raise ValueError('Unknown prerequisite action')
        ai_core.add_user_program_dirs()
        if not first_agent.has_tool('mise'):
            raise ValueError('Install the prerequisite manager first')
        argv = first_agent.node_step()
        step = install_recipes.Step('command',[shlex.join(argv)],[argv])
        public = {'command':'node','name':'Node.js','action':'install','commands':step.commands,
                  'note':'','url':'','data':[],'installed':first_agent.node_ready(),'version':'','source':'',
                  'runnable':True,'external':True,'logins':[]}
        return Plan(public,[],step)
    command, action = params['command'], params['action']
    linux = sys.platform.startswith('linux')
    if action not in ('install', 'update', 'uninstall', 'login', 'logout', 'verify') and not (linux and action == 'repair'):
        raise ValueError('Unknown agent action')
    ai_core.add_user_program_dirs()
    agent = next((item for item in agents.list_agents() if item.command == command), None)
    harness = harnesses.get(command)
    if agent is None or harness is None:
        raise ValueError('Unavailable agent')
    public = {'command':command, 'name':agent.name, 'action':action, 'commands':[],
              'note':'', 'url':'', 'data':[], 'installed':bool(agent.installed), 'version':agent.version, 'source':agent.source, 'runnable':False, 'external':False, 'logins':[]}
    if action in ('install','update','repair','uninstall'):
        if ('login' in params or (action != 'install' and not agent.installed)
                or (linux and action == 'install' and agent.installed)):
            raise ValueError('Invalid lifecycle action')
        binding = ()
        if linux and action in ('update', 'repair'):
            step, binding = _maintenance(agent, harness, action == 'repair')
        else:
            step = install_recipes.choose(harness.install, action, agent.source)
            if (linux and action == 'install' and step and step.kind == 'package' and step.run
                    and step.run[0][1] == 'pacman' and not _pacman_has(step.run[0][-1])):
                ways = [way for way in harness.install if way.kind != 'package']
                ways.append(harnesses.Way('manual', url=harness.homepage))
                step = install_recipes.choose(ways)
        if step is None:
            raise ValueError('No installation recipe')
        public.update(commands=step.commands, note=step.note, url=step.url,
                      data=list(harness.data) if action == 'uninstall' else [],
                      runnable=bool(step.run and not step.installer), external=True)
        return Plan(public, [], step, binding)
    if not agent.installed:
        raise ValueError('Agent is not installed')
    if action == 'logout':
        if 'login' in params or not harness.logout:
            raise ValueError('No registered sign-out command')
        argv = list(harness.logout)
    elif action == 'verify':
        if 'login' in params:
            raise ValueError('Invalid test request')
        argv = first_agent.verify_argv(command)
        if not argv:
            raise ValueError('No fixed test command')
        argv = list(argv)
        public['note'] = first_agent.TEST_PROMPT
    else:
        access = harness.access() if harness.access else None
        logins = list(access.logins) if access else []
        index = params.get('login', 0)
        if type(index) is not int or not 0 <= index < len(logins):
            raise ValueError('No registered sign-in command')
        argv = list(logins[index].argv)
        public['logins'] = [item.label for item in logins]
        public['note'] = logins[index].note
    binary = shutil.which(argv[0]) if argv else None
    if not binary:
        raise ValueError('Program unavailable')
    argv[0] = binary
    public.update(commands=[shlex.join(argv)], runnable=True)
    return Plan(public, argv)


class Actions:
    def __init__(self, settings_path: Path | None):
        self.settings_path = settings_path
        self.previews: dict[str, tuple[float, dict, Plan]] = {}
        self.verifications: dict[str, tuple[str, tempfile.TemporaryDirectory, str]] = {}

    def preview(self, params: dict) -> dict:
        plan = resolve(params)
        now = time.monotonic()
        self.previews = {key:value for key,value in self.previews.items() if now-value[0] < TTL}
        while len(self.previews) >= 16:
            del self.previews[next(iter(self.previews))]
        token = uuid.uuid4().hex if plan.public['runnable'] else None
        if token:
            self.previews[token] = (now, dict(params), plan)
        return {**plan.public, 'preview':token}

    def apply(self, token: str, sessions) -> dict:
        if token not in self.previews:
            raise ValueError('Unknown agent action preview')
        created, params, previous = self.previews[token]
        if time.monotonic()-created >= TTL:
            raise ValueError('Agent action preview expired')
        plan = resolve(params)
        if not plan.public['runnable'] or plan.signature() != previous.signature():
            raise ValueError('Agent action changed; preview again')
        if params['action'] in ('update','repair','uninstall') and any(
                session.command == params['command'] and sessions.poll(session) is None
                for session in sessions.items.values()):
            raise ValueError('Finish the owned agent before updating or removing it')
        if plan.public['external']:
            assert plan.step is not None
            if not install_recipes.run(plan.step):
                raise ValueError('No terminal available')
            result = {'external':True}
        else:
            env = dict(os.environ)
            ai_core.drop_agent_session_vars(env)
            ai_core.add_user_program_dirs(env)
            env.update(TERM='xterm-256color', COLORTERM='truecolor', MAPRISMA_NO_PROVIDERS='1')
            env.pop('MAPRISMA_PAGE', None)
            env.pop('MAPRISMA_VIEW', None)
            temporary = tempfile.TemporaryDirectory(prefix='maprisma-agent-test-') if params['action'] == 'verify' else None
            cwd = temporary.name if temporary else str(Path.home())
            try:
                ident = sessions.start(params['command'], plan.argv, cwd, env)
            except BaseException:
                if temporary:
                    temporary.cleanup()
                raise
            if temporary:
                self.verifications[ident] = (params['command'], temporary, '')
            result = {'session':ident, 'command':plan.public['name'], 'path':cwd}
        del self.previews[token]
        return result

    def observe(self, ident: str, result: dict) -> None:
        if ident not in self.verifications:
            return
        command, temporary, tail = self.verifications[ident]
        tail = (tail + result['text'])[-4096:]
        self.verifications[ident] = (command, temporary, tail)
        if not result['ended']:
            return
        try:
            cleaned = re.sub(r'\x1b\[[0-?]*[ -/]*[@-~]', '', tail)
            answer = first_agent.answer_ok(cleaned.encode(), result['exit_code'] == 0)
            if answer:
                state = dict(settings_schema.value(ai_core.load_settings(self.settings_path), 'first_agent'))
                verified = state.get('verified', [])
                verified = [item for item in verified if isinstance(item,str) and item != command] if isinstance(verified,list) else []
                ai_core.update_settings(self.settings_path,
                    first_agent={**state, 'verified':verified+[command]})
        except (OSError, ValueError):
            result['verification_failed'] = True
        finally:
            self.forget(ident)

    def forget(self, ident: str):
        item = self.verifications.pop(ident, None)
        if item:
            item[1].cleanup()

    def close(self):
        for ident in list(self.verifications):
            self.forget(ident)
