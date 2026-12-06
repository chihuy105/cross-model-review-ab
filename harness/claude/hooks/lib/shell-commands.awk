function base(w) {
  sub(/.*\//, "", w)
  return w
}

function end_word() {
  if (!have) return
  gsub(/[\t\n]/, " ", word)
  if (want_tag) {
    hd_n++
    hd_tag[hd_n] = word
    hd_dash[hd_n] = want_dash
    want_tag = 0
  } else {
    nw++
    words[nw] = word
  }
  word = ""
  have = 0
}

function has(from, w,   k) {
  for (k = from; k <= nw && words[k] != "--"; k++)
    if (words[k] == w || index(words[k], w "=") == 1) return 1
  return 0
}

function agent(from,   k) {
  for (k = from; k <= nw && words[k] != "--"; k++) {
    if (words[k] == "--agent" && k < nw) return words[k + 1]
    if (index(words[k], "--agent=") == 1) return substr(words[k], 9)
  }
  return ""
}

function end_cmd(   i, k, head, kind, out) {
  end_word()
  i = 1
  while (i <= nw) {
    head = base(words[i])
    if (words[i] ~ /^(\{|\}|!|if|then|else|elif|do|while|until)$/ || words[i] ~ /^[A-Za-z_][A-Za-z0-9_]*=/) {
      i++
      continue
    }
    if (head == "env") {
      i++
      while (i <= nw && words[i] ~ /^-/) { if (words[i] ~ /^-[uCS]$/) i++; i++ }
      continue
    }
    if (head == "exec") {
      i++
      while (i <= nw && words[i] ~ /^-/) { if (words[i] == "-a") i++; i++ }
      continue
    }
    if (head == "command" && words[i + 1] !~ /^-[vV]$/) {
      i++
      while (i <= nw && words[i] ~ /^-/) i++
      continue
    }
    if (head == "nohup") {
      i++
      continue
    }
    if (head == "time") {
      i++
      while (i <= nw && words[i] ~ /^-/) i++
      continue
    }
    if (head == "timeout") {
      i++
      while (i <= nw && words[i] ~ /^-/) { if (words[i] ~ /^-[sk]$/) i++; i++ }
      if (i <= nw) i++
      continue
    }
    if (head ~ /^(bash|sh|zsh)$/ && i < nw && words[i + 1] !~ /^-/) {
      i++
      continue
    }
    break
  }
  if (i <= nw) {
    head = base(words[i])
    kind = "-"
    if (head == "agent-build.sh" || (head == "agent-run.sh" && agent(i + 1) == "BuildAgent")) {
      kind = has(i + 1, "--resume") ? "resume" : "build"
      if (has(i + 1, "--print-chain")) kind = "-"
    }
    out = kind "\t" head
    for (k = i; k <= nw; k++) out = out "\t" words[k]
    print out
  }
  for (k in words) delete words[k]
  nw = 0
}

function scan(line,   i, len, c, c2) {
  len = length(line)
  for (i = 1; i <= len; i++) {
    c = substr(line, i, 1)
    if (esc) { word = word c; have = 1; esc = 0; continue }
    if (in_s) { if (c == "'") in_s = 0; else word = word c; continue }
    if (in_d) {
      if (c == "\\") esc = 1
      else if (c == "\"") in_d = 0
      else word = word c
      continue
    }
    if (c == "\\") { esc = 1; have = 1; continue }
    if (c == "'") { in_s = 1; have = 1; continue }
    if (c == "\"") { in_d = 1; have = 1; continue }
    if (c == "#" && !have) break
    if (c == " " || c == "\t") { end_word(); continue }
    c2 = substr(line, i, 2)
    if (substr(line, i, 3) == "<<<") { end_word(); i += 2; continue }
    if (c2 == "<<") {
      end_word()
      i++
      want_dash = 0
      if (substr(line, i + 1, 1) == "-") { want_dash = 1; i++ }
      want_tag = 1
      continue
    }
    if (c2 == "&&" || c2 == "||") { end_cmd(); i++; continue }
    if (c == ";" || c == "|" || c == "(" || c == ")") { end_cmd(); continue }
    if (c == "&" && substr(line, i - 1, 1) != ">" && substr(line, i + 1, 1) != ">") { end_cmd(); continue }
    word = word c
    have = 1
  }
  if (in_s || in_d) { word = word "\n"; return }
  if (esc) { esc = 0; return }
  end_cmd()
  if (hd_n) { hd_on = 1; hd_i = 1 }
}

hd_on {
  t = $0
  if (hd_dash[hd_i]) sub(/^\t+/, "", t)
  if (t == hd_tag[hd_i] && ++hd_i > hd_n) { hd_on = 0; hd_n = 0 }
  next
}

{ scan($0) }

END { end_cmd() }
