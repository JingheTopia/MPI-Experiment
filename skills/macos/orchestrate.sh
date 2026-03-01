#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AGENT_DIR="$SCRIPT_DIR/.agent"
TASK_FILE="$AGENT_DIR/task.md"
PLAN_FILE="$AGENT_DIR/plan.md"
REVIEW_FILE="$AGENT_DIR/review.md"
PLANNER_PROMPT="$AGENT_DIR/prompt_planner.md"
CODER_PROMPT="$AGENT_DIR/prompt_coder.md"
REVIEWER_PROMPT="$AGENT_DIR/prompt_reviewer.md"

CYAN='\033[0;36m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BOLD='\033[1m'
NC='\033[0m'

init() {
  mkdir -p "$AGENT_DIR"
}

pause_enter() {
  local msg="$1"
  echo ""
  echo -e "${YELLOW}  >> ${msg}${NC}"
  echo "     Press Enter to continue..."
  read -r
}

show_instruction() {
  local label="$1"
  local pfile="$2"
  echo ""
  echo -e "${CYAN}================================================${NC}"
  echo -e "${CYAN}  Go to ${label} and send:${NC}"
  echo ""
  echo -e "  ${BOLD}#file:${pfile}  Execute these instructions.${NC}"
  echo ""
  echo -e "${CYAN}================================================${NC}"
}

write_planner_prompt() {
  local mode="${1:-plan}"
  local task
  task="$(cat "$TASK_FILE" 2>/dev/null || echo 'no task found')"

  local review_section=""
  if [[ "$mode" == "review" && -f "$REVIEW_FILE" ]]; then
    review_section="$(printf '\n## Reviewer feedback\n'; cat "$REVIEW_FILE")"
  fi

  printf '%s\n' \
"## Your role
You are the Planner. Read the code and write an implementation plan.

## Rules
- Do NOT modify any source code files
- Do NOT implement anything
- Write your plan to: ${PLAN_FILE}
- When plan.md is written, STOP immediately

## Task
${task}
${review_section}

## Steps
1. Read main.f90 and mod_dimen.f90 to understand the structure
2. Find all modules with OpenMP directives or J-direction loops
3. Write your plan to ${PLAN_FILE}

## plan.md format

### Goal
(one sentence)

### Files to modify
- fortran_new/xxx.f90 -- what changes

### Files to create
- fortran_new/mod_mpi.f90 -- purpose

### Implementation steps
1. (specific)
2. ...

### Do NOT touch
- inputfile/ directory
- result/ output format

### How to verify
- how to confirm correctness

## STOP
Write plan.md then STOP. Do not do anything else." > "$PLANNER_PROMPT"
}

write_coder_prompt() {
  local plan
  plan="$(cat "$PLAN_FILE" 2>/dev/null || echo 'plan.md not found')"

  printf '%s\n' \
"## Your role
You are the Coder. Implement the plan below.

## Rules
- Only modify files listed in the plan
- Do NOT touch any other files
- Match existing Fortran code style
- When all changes are done, STOP immediately

## Plan
${plan}

## STOP
Finish all code changes then STOP. Do not do anything else." > "$CODER_PROMPT"
}

write_reviewer_prompt() {
  local plan
  plan="$(cat "$PLAN_FILE" 2>/dev/null || echo 'plan.md not found')"

  printf '%s\n' \
"## Your role
You are the Reviewer. Review the code changes and write a review.

## Rules
- Do NOT modify any source code files
- Write your review to: ${REVIEW_FILE}
- When review.md is written, STOP immediately

## Original plan
${plan}

## Steps
1. Read each file listed in the plan under Files to modify
2. Check for: missing changes, bugs, MPI boundary issues, compile errors
3. Write review to ${REVIEW_FILE}

## review.md format

### Verdict
APPROVED
(or)
REQUEST_CHANGES

### Must fix
- filename line ~N: problem

### Suggestions
- optional

### Summary
(2-3 sentences)

## STOP
Write review.md then STOP. Do not do anything else." > "$REVIEWER_PROMPT"
}

run() {
  init

  if [[ ! -f "$TASK_FILE" ]]; then
    echo "ERROR: .agent/task.md not found. Please create it first."
    exit 1
  fi

  echo ""
  echo -e "${BOLD}  Multi-Agent Collaboration${NC}"
  echo ""
  echo "  Task file: $TASK_FILE"
  echo "  Contents:"
  head -5 "$TASK_FILE" | sed 's/^/    /'
  echo ""
  echo "  Open 3 Copilot Agent windows (mode: Agent):"
  echo "  Window 1 -- Claude  (Planner)"
  echo "  Window 2 -- Codex   (Coder)"
  echo "  Window 3 -- Claude  (Reviewer)"
  pause_enter "Ready? Press Enter to start"

  local cycle=0
  local max_cycles=5

  while [[ $cycle -lt $max_cycles ]]; do

    # Planner
    if [[ $cycle -eq 0 ]]; then
      write_planner_prompt "plan"
    else
      write_planner_prompt "review"
    fi

    show_instruction "Window 1 (Planner - Claude)" ".agent/prompt_planner.md"
    pause_enter "Wait for Window 1 to finish, then press Enter"

    if [[ ! -f "$PLAN_FILE" ]]; then
      echo -e "${YELLOW}  WARNING: .agent/plan.md not found${NC}"
      pause_enter "Make sure plan.md exists, then press Enter"
    fi
    echo -e "${GREEN}  OK: Plan ready${NC}"

    # Coder
    write_coder_prompt
    show_instruction "Window 2 (Coder - Codex)" ".agent/prompt_coder.md"
    pause_enter "Wait for Window 2 to finish, then press Enter"
    echo -e "${GREEN}  OK: Code changes done${NC}"

    # Reviewer
    write_reviewer_prompt
    show_instruction "Window 3 (Reviewer - Claude)" ".agent/prompt_reviewer.md"
    pause_enter "Wait for Window 3 to finish, then press Enter"

    if [[ ! -f "$REVIEW_FILE" ]]; then
      echo -e "${YELLOW}  WARNING: .agent/review.md not found${NC}"
      pause_enter "Make sure review.md exists, then press Enter"
    fi

    if grep -q "APPROVED" "$REVIEW_FILE" 2>/dev/null; then
      echo ""
      echo -e "${GREEN}${BOLD}  APPROVED -- Task complete!${NC}"
      echo "  Run: git diff"
      return 0
    else
      cycle=$(( cycle + 1 ))
      echo ""
      echo -e "${YELLOW}  REQUEST_CHANGES -- Starting cycle ${cycle}...${NC}"
    fi

  done

  echo -e "${YELLOW}  Max cycles (${max_cycles}) reached.${NC}"
}

# Args
RESUME=false
TASK=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --resume) RESUME=true; shift ;;
    -t|--task) TASK="$2"; shift 2 ;;
    -h|--help)
      echo "Usage:"
      echo "  ./orchestrate.sh --resume       use existing .agent/task.md"
      echo "  ./orchestrate.sh -t 'task'      create task from command line"
      exit 0 ;;
    *) echo "Unknown option: $1"; exit 1 ;;
  esac
done

if [[ -n "$TASK" ]]; then
  init
  printf '# Task\n%s\n\n# Submitted: %s\n' "$TASK" "$(date)" > "$TASK_FILE"
  rm -f "$PLAN_FILE" "$REVIEW_FILE"
fi

if [[ ! -f "$AGENT_DIR/task.md" ]]; then
  echo "ERROR: No task found."
  echo "Use --resume (with existing task.md) or -t 'task description'"
  exit 1
fi

run
