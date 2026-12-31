# Fragments shared by the model files in models/. It takes `pkgs`, and only
# because the pinned chat template below is a fixed-output derivation:
# models/default.nix imports it once and passes it to every file as `modelLib`. A
# model file never imports it itself.
#
# The convention is owned by skills/model-files/references/module-shape.md.
{pkgs}: let
  lib = pkgs.lib;

  # Request-level DRY, as a corrective fragment. The same four numbers reach
  # llama.cpp as `--dry-*` server flags through `dryArgs` for a model that sets it
  # once, and as request parameters for a model that sets it per role. It is not a
  # variant of its own: `:dry` and `:dry-budget-*` were retired on 2026-11-19
  # because they multiplied every id a model served by seven to carry two knobs that
  # belong to a role. DRY and a reasoning budget are composed into the role that a
  # measurement asks for them on, and each role already carries its budget.
  dryParams = {
    dry_multiplier = 0.4;
    dry_base = 1.75;
    dry_allowed_length = 3;
    dry_penalty_last_n = 2048;
  };

  # The served constants every entry inherits unless it writes its own.
  # `ttl` is llama-swap's idle window: ten minutes, so loaded is not in use.
  defaults = {
    ttl = 600;
  };

  # The window limits a deploy must respect, owned here so the range check and
  # its message read the same numbers: below 32k the working set does not fit,
  # past 256k the models lose information retrieval.
  policy = {
    floor = 32768;
    ceiling = 262144;
  };

  # Measured 2026-12-30 on the Ora Qwen4 2.6 bpw shard: direct load needs CPU
  # PLE, lazy load and no managed memory. The guard is keyed on the exact path;
  # every other GGUF, including other Qwen4 builds, keeps the host profile.
  oraModel = "/models/ora-computing-qwen4-35b-a3b/Qwen4-35B-A3B-Ora-2.6bpw-00001-of-00002.gguf";
  oraGuardFlags = ["--load-mode none" "--lazy-mode on" "-ot per_layer_token_embd=CPU"];
  oraGuardArgs = builtins.concatStringsSep " " oraGuardFlags;
  oraGpuEnv = "GGML_CUDA_ENABLE_UNIFIED_MEMORY=0";

  # What the five role profiles hold equal, so no role can invalidate the spec preset
  # its `cmd` drafts with. `top_p` is 0.95 from `thinking`/`coding` instead of 0.8 from
  # `instruct`/`agent`: the reference's measured default id is `thinking`, so the roles
  # keep the geometry their control was taken on. `repeat_penalty` is 1.0, the value of
  # three of the four base profiles. `presence_penalty` and DRY are 0 as a correction
  # of this GGUF, not as a role value: the copy round of 2026-11-16 (`presence_penalty 0
  # with DRY on` 0/10, `dry_multiplier 0` 10/10) took both to 0, and the bare id serves
  # them at 0 too. XTC stays out: it is a roleplay sampler.
  roleBase = {
    top_p = 0.95;
    top_k = 20;
    min_p = 0.0;
    presence_penalty = 0.0;
    repeat_penalty = 1.0;
    dry_multiplier = 0.0;
  };

  # The words the sampler forces into the thinking block when a budget runs out. They are not
  # cosmetic: llama.cpp forces the message token by token with every other logit at -inf and
  # then forces the closing tag, so it becomes the model's own last thought. Hence the first
  # person (the model must read it as its own conclusion), the named failure instead of the
  # symptom, and an imperative ending with no negation — a "don't loop" primes the pattern it
  # fights. Decided 2026-11-20 from the two alternatives in
  # skills/sampling/references/reasoning-budget.md.
  budgetMessage = "I'm repeating myself and learning nothing. Act now and finish the task.";

  # Reasoning off through the chat template, not through a sampling value. The server
  # defaults carry the sampling; this only closes the thinking block. It reaches the
  # `instruct` role as an argument of `mkRoles` below, not by sitting in whatever set
  # surrounds it. `profiles.noThink` stays as an alias for the three model files that
  # read it; the binding carries the `Params` suffix so neither alias reads as `x = x;`.
  noThinkParams = {
    chat_template_kwargs = {
      enable_thinking = false;
    };
  };

  # The roles of a coding loop, as a function of the two fragments it composes. The
  # dependency is in the signature, not in the surrounding `let`, so moving either
  # binding or making `profiles` recursive cannot silently change what this captures:
  # the deploy of 2026-11-18 failed with `error: undefined variable 'noThink'` on
  # exactly that. One entry serves them all through `mkFilters`, so the values are
  # request-level: one `cmd`, one speculative preset, no reload between them. Each role
  # moves exactly one axis off the `roleBase` it is given — `instruct` is the exception:
  # it adds the thinking-off trait instead. The axis and its reason are stated on each
  # entry. `reasoning_budget_tokens` is the field that bounds a thinking block, and every role
  # that carries one also carries `budgetMessage`, defined above: the forced text is part of the
  # brake, not decoration, so it travels with the budget instead of being a variant.
  #
  # The key is `reasoning_budget_tokens`, NOT `reasoning_budget`. The server reads it by that name
  # (`tools/server/server-common.cpp`, `json_value(body, "reasoning_budget_tokens", …)` at the
  # commit this host builds, b11960 / 8642541), so the shorter key this library shipped until
  # 2026-11-26 was silently ignored: no budget was ever applied, in any role, on any model.
  # Measured against the served model that day: `reasoning_budget: 600` left a thinking block at
  # ~875 tokens with no forced message, and `reasoning_budget_tokens: 600` cut it at ~643 and
  # injected the message (`forced=YES`). The message key `reasoning_budget_message` is correct as
  # it stands. `/props` shows the defaults and never lists a budget, so the field cannot be checked
  # from there — only from the forcing, which is what the probe looked for.
  mkRoles = {roleBase, noThinkParams, budgetMessage}: {
    # Plans. Axis: budget 6144, the larger of the two budgets this library ships,
    # because this role writes the longest single thinking block. Temperature stays
    # at `thinking`'s 1.0 — a plan explores, and the budget bounds it instead.
    planner = roleBase // {
      temperature = 1.0;
      reasoning_budget_tokens = 6144;
      reasoning_budget_message = budgetMessage;
    };

    # Writes the code. Axis: temperature 0.6, `coding`'s value. No budget: a chain
    # forced shut mid-edit truncates the work instead of ending a loop.
    implementer = roleBase // {temperature = 0.6;};

    # Reads code and judges it. Axis: budget 4096, the smaller shipped budget, for a
    # bounded judgement; temperature is `coding`'s 0.6. The control's reviewer row is
    # 0/6 and its failures were timeouts, which is what a budget cuts.
    reviewer = roleBase // {
      temperature = 0.6;
      reasoning_budget_tokens = 4096;
      reasoning_budget_message = budgetMessage;
    };

    # Dispatches and triages. Axis: budget 4096, at `agent`'s temperature 0.7. It is
    # the loop that repeats until it times out, and the budget is the loop brake this
    # entry relies on.
    supervisor = roleBase // {
      temperature = 0.7;
      reasoning_budget_tokens = 4096;
      reasoning_budget_message = budgetMessage;
    };

    # Resolves a merge between two written sides. Axis: temperature 0.7, from
    # `instruct`/`agent`: it chooses between what exists instead of composing new
    # code. No budget, for the same reason as the implementer.
    integrator = roleBase // {temperature = 0.7;};

    # The only role with the thinking block closed: the `noThinkParams` argument
    # carries `chat_template_kwargs.enable_thinking = false`, the mechanism three model
    # files already serve. Reasoning off is a general-purpose variant, not a stage
    # of the coding loop, so it is a role of its own and it keeps `roleBase`: the
    # same top_k/top_p/min_p as the rest, because the spec preset in `cmd` is
    # shared. Temperature 0.7 is what the reference's `:instruct` id served and
    # what the `instruct`/`agent` family uses.
    #
    # Not the same thing as `profiles.instruct`, despite the name: that profile is
    # sampling only (temperature, top_p, presence) with reasoning left on, and it
    # is what four fork and David AU files serve. This role takes the trait, not
    # the sampling. Renaming the old profile touches seven files and is another
    # session.
    instruct = roleBase // noThinkParams // {temperature = 0.7;};
  };

  # `--flag value`, or nothing when the knob is left at the server default.
  flag = name: value:
    if value == null
    then ""
    else "${name} ${toString value}";

  renderFlags = parts:
    builtins.concatStringsSep " " (builtins.filter (part: part != "") parts);

  # One `--spec-type` value plus the draft knobs llama.cpp 0.9.0 exposes today.
  draftPath = type: {draft ? null, nMin ? null, nMax ? null, pMin ? null}:
    renderFlags [
      "--spec-type ${type}"
      (flag "-md" draft)
      (flag "--spec-draft-n-min" nMin)
      (flag "--spec-draft-n-max" nMax)
      (flag "--spec-draft-p-min" pMin)
    ];

  # The chat template `qwenTemplateArgs` points at. It is fetched from the commit
  # instead of read out of the `/models/templates/` checkout, and the bytes are the
  # same: qwen3.8-froggeric-v22.5, 28,234 B, sha256 e57684ba…5349c4b2. That
  # checkout stops being a dependency of the build, and moving to another template
  # is now a two-hash diff — this `hash` and this URL's commit — instead of a
  # `git pull` inside `/models/` that no commit here would record. The pin changes
  # no behaviour, so it needs no new CORE: the run below stands for it.
  qwenTemplate = pkgs.fetchurl {
    url = "https://huggingface.co/froggeric/Qwen-Fixed-Chat-Templates/resolve/855bffc49448e299789730ff92c9b8d834d6cc14/chat_template.jinja";
    hash = "sha256-5XaEuuQVYhGlVHPFpjvpdqQFo3q1vlrg5avx31NJxLI=";
  };
in {
  inherit defaults policy oraModel oraGuardFlags oraGuardArgs oraGpuEnv;

  # Host invariants: offload every layer to the GPU, flash attention, one slot and
  # the Jinja chat template. Every model on this host carries them.
  deviceArgs = ''
    -ngl 99 -fa 1
    --parallel 1
    --jinja
  '';

  # Cache overhead measured on Unsloth-Qwen3.5-9B at llama.cpp 0.9.0: the default
  # 32 checkpoints hold ~1.4 GiB, four hold ~70 MiB. `--cache-ram 0` is the other
  # measured setting; a file that needs it, or that has no measurement of its own,
  # writes its flags instead of interpolating this fragment.
  checkpointArgs = ''
    --cache-ram 512 --ctx-checkpoints 4
  '';

  # Measured on Qwen3.5-9B-UD-Q4_K_XL.gguf, battery 2026-11-12 (llama.cpp 0.9.0):
  # tg64 base 11.10, `-b 256 -ub 128` won, and `-ctk f16 -ctv f16` beat every
  # quantised KV. A file inherits this only when its own header comment cites the
  # battery of its own GGUF; otherwise it writes the flags by hand, because a value
  # measured on another GGUF is not evidence for this one.
  memDefault = ''
    -b 256 -ub 128 -ctk f16 -ctv f16
  '';

  # DRY as server flags, for a model that sets it once for every request. Only
  # `--dry-allowed-length 3` is here: the files that serve 2 write the block
  # themselves, since that number is a per-GGUF value, not a default.
  dryArgs = ''
    --dry-multiplier 0.4 --dry-base 1.75 --dry-allowed-length 3 --dry-penalty-last-n 2048
  '';

  # The request-level form of the same four numbers, for a role that a measurement
  # asks for DRY on: a file writes `modelLib.profiles.roles.supervisor
  # // modelLib.dryParams`.
  inherit dryParams;

  # The fixed chat template of the Qwen family (3.5/3.6/3.8): froggeric
  # qwen3.8-v22.5 over whatever template the GGUF embeds. A model adopts it when
  # its own test round runs, not before. It rests on one guarded CORE of the
  # reference model on 2026-11-17 against the pre-DRY bare id: 28 OK against 13,
  # timeouts 5 against 24, and blocked writes down to three rows, none of them an
  # evaluator pass. Caveat: `t07` regressed 2/3 → 0/3 and the sample is one CORE, so
  # it is a baseline, not a law.
  qwenTemplateArgs = ''
    --chat-template-file ${qwenTemplate}
  '';

  # Request-level sampling, one attrset per role. The values are what the files
  # already served: where two of them disagreed, the majority value is here and the
  # file overrides it with `//`.
  profiles = {
    # Reasoning on, general prompts. The default role of most files.
    thinking = {
      temperature = 1.0;
      top_p = 0.95;
      top_k = 20;
      min_p = 0.0;
      presence_penalty = 1.5;
      repeat_penalty = 1.0;
    };

    # Reasoning on, code.
    coding = {
      temperature = 0.6;
      top_p = 0.95;
      top_k = 20;
      min_p = 0.0;
      presence_penalty = 0.0;
      repeat_penalty = 1.0;
    };

    # No reasoning: a model that does not reason, or one whose chain is left alone
    # for the instruct variant.
    instruct = {
      temperature = 0.7;
      top_p = 0.8;
      top_k = 20;
      min_p = 0.0;
      presence_penalty = 1.5;
      repeat_penalty = 1.0;
    };

    # Alias of the `let`-bound `noThinkParams`: the three model files that serve this
    # filter read it here, and `roles` receives the same binding through `mkRoles`.
    # The key stays `noThink` and the binding carries the `Params` suffix, so this
    # alias is not an `x = x;` that only the set's non-recursiveness keeps from
    # looping.
    noThink = noThinkParams;

    # Agentic default of a model that samples its own agent loop.
    agent = {
      temperature = 0.7;
      top_p = 0.8;
      top_k = 20;
      min_p = 0.0;
      presence_penalty = 1.5;
      repeat_penalty = 1.1;
    };

    # The roles of a coding loop, built by `mkRoles`: the fragments it composes travel as
    # arguments, so this key depends on nothing that surrounds it.
    roles = mkRoles {inherit roleBase noThinkParams budgetMessage;};
  };

  # `{setParamsByID = …;}` for exactly the roles it is given: `default` renders as
  # the bare `${MODEL_ID}`, every other role as `${MODEL_ID}:<role>`. A file passes
  # only the roles it serves, so no variant appears on a model that had none.
  mkFilters = roles: {
    setParamsByID = builtins.listToAttrs (map (role: {
        name =
          if role == "default"
          then "\${MODEL_ID}"
          else "\${MODEL_ID}:${role}";
        value = roles.${role};
      }) (builtins.attrNames roles));
  };

  # `--spec-*` are server flags: they go in `cmd`, never in `filters`. The knobs are
  # the ones a model file already carries; the type name is llama.cpp's. `mtp` stays
  # because live files interpolate it and its head is embedded in the GGUF they
  # serve. `eagle` was dropped because no model file interpolates it and the EAGLE3
  # entry is not written yet — the draft does exist
  # (`/models/Qwen3.5-9B-Eagle3-ShareGPT-Q4_K_M.gguf`, 272 MiB), it loads on 1.0.0
  # and measured 1.159x global at `n-max 1`, which is poison for prose and json,
  # -6.7 % on code and +861 MiB: put the fragment back when that entry is written.
  # `dspark` was dropped because no draft GGUF exists for it at all. `dflash` was
  # never here and does not belong: its draft fails to load on 1.0.0
  # (`dflash.attention.causal` type) and is not going to be reconverted.
  specArgs = {
    mtp = draftPath "draft-mtp";
  };

  # Poka-yoke for the rules a hand edit can break without any other signal: a window
  # outside the 32k..256k policy, a speculative knob with no family in `--spec-type`,
  # a model path that is not `/models/<folder>/<name>.gguf`, and a second `-ngl 99`
  # copied into a `cmd` that already takes `deviceArgs`. `models/default.nix` applies
  # this to every entry and fails evaluation with the list, so a deploy stops before
  # the load. `filters` carries request parameters, never `--spec-*`: those are
  # server flags.
  checkModel = id: cfg: let
    cmd = lib.replaceStrings ["\n" "\t"] [" " " "] (cfg.cmd or "");
    match1 = re: let m = builtins.match re cmd; in if m == null then null else lib.head m;
    ctx = let m = match1 ".*--ctx-size ([0-9]+).*"; in if m == null then null else lib.toInt m;
    model = match1 ".*--model (/models/[^/ ]+/[^/ ]+\\.gguf).*";
    specType = let m = match1 ".*--spec-type ([^ ]+).*"; in if m == null then "" else m;
    filters = builtins.toJSON (cfg.filters or {});
    rawEnv = cfg.env or [];
    envIsList = builtins.isList rawEnv;
    env = if envIsList then rawEnv else [];
    badEnv = builtins.filter (entry: if builtins.isString entry then builtins.match "[A-Za-z_][A-Za-z0-9_]*=.*" entry == null else true) env;
    umaOff = builtins.elem oraGpuEnv env;
    isOra = model == oraModel;
    guardMissing = builtins.filter (flag: !(lib.hasInfix flag cmd)) oraGuardFlags;
  in
    (lib.optional (ctx == null) "${id}: cmd has no --ctx-size")
    ++ (lib.optional (ctx != null && (ctx < policy.floor || ctx > policy.ceiling)) "${id}: --ctx-size ${toString ctx} is outside the ${toString policy.floor}..${toString policy.ceiling} policy")
    ++ (lib.optional (model == null) "${id}: --model is not /models/<folder>/<name>.gguf")
    ++ (lib.optional (builtins.length (lib.splitString "-ngl 99" cmd) != 2) "${id}: cmd must carry -ngl 99 exactly once (use modelLib.deviceArgs, not a copy)")
    ++ (lib.optional (lib.hasInfix "--spec-draft-" cmd && !(lib.hasInfix "draft-" specType)) "${id}: a --spec-draft-* knob with no draft family in --spec-type")
    ++ (lib.optional (lib.hasInfix "--spec-ngram-" cmd && !(lib.hasInfix "ngram-" specType)) "${id}: a --spec-ngram-* knob with no ngram-mod in --spec-type")
    ++ (lib.optional (lib.hasInfix "--spec-" filters) "${id}: --spec-* are server flags and belong in cmd, never in filters")
    ++ (lib.optional (!envIsList) "${id}: env must be a list of NAME=value strings")
    ++ (lib.optional (envIsList && badEnv != []) "${id}: env entries must be NAME=value strings")
    ++ (if isOra
      then
        (lib.optional (!umaOff) "${id}: the Ora Qwen4 shard must set env = [\"${oraGpuEnv}\"]")
        ++ builtins.map (flag: "${id}: the Ora Qwen4 shard cmd must carry '${flag}'") guardMissing
      else
        lib.optional umaOff "${id}: ${oraGpuEnv} belongs only to the Ora Qwen4 shard");
}
