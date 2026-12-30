// agenda.cl — Live Task Agenda & Mid-Task Interruption / Steering Queue
import std.sysutil
import core

model AgendaStep:
    id: int
    goal: string
    status: string

model AgendaState:
    active_goal: string
    paused: int
    cancelled: int
    steer_note: string
    steps: vector[AgendaStep]

fn agenda_new() -> AgendaState:
    return AgendaState("", 0, 0, "", [])

fn agenda_start(&ag: AgendaState, goal: string):
    ag.active_goal = goal
    ag.paused = 0
    ag.cancelled = 0
    ag.steer_note = ""
    ag.steps = [AgendaStep(1, goal, "running")]

fn agenda_steer(&ag: AgendaState, new_instruction: string):
    ag.steer_note = new_instruction
    list_push(ag.steps, AgendaStep(list_size(ag.steps) + 1, new_instruction, "steered"))

fn agenda_pause(&ag: AgendaState):
    ag.paused = 1

fn agenda_resume(&ag: AgendaState):
    ag.paused = 0

fn agenda_cancel(&ag: AgendaState):
    ag.cancelled = 1
    ag.paused = 0
    i := 0
    while i < list_size(ag.steps):
        if ag.steps[(i)].status == "pending" or ag.steps[(i)].status == "running":
            ag.steps[(i)].status = "cancelled"
        i = i + 1
