# A step the owner owes on an Opportunity (release one spec, section 10), with a kind, a due date,
# and where it came from: an Email, an Interview, or the owner by hand.
#
# It closes as Done or Not needed, by hand or by itself. An automatic close keeps its reason and,
# when an Email showed it, that Email. Any close can be reopened. Closed Follow-ups stay on the
# Opportunity for its timeline.
class FollowUp < ApplicationRecord
  KINDS = { reply_owed: "reply_owed", deadline: "deadline", prep: "prep", thank_you: "thank_you", own: "own" }.freeze
  SOURCES = { email: "email", interview: "interview", by_hand: "by_hand" }.freeze
  STATES = { open: "open", done: "done", not_needed: "not_needed" }.freeze
  # The kinds that are asks (the asks scope).
  ASK_KINDS = %w[reply_owed deadline].freeze

  # Why a Follow-up closed. Everything but by_hand is an automatic close.
  CLOSED_REASONS = %w[
    by_hand reply_sent deadline_done thank_you_sent interview_started interview_cancelled final_stage stale_backfill
  ].freeze

  belongs_to :opportunity
  belongs_to :email, optional: true
  belongs_to :interview, optional: true
  belongs_to :closed_by_email, class_name: "Email", optional: true

  enum :kind, KINDS, validate: true
  enum :source, SOURCES, prefix: :from, validate: true
  enum :state, STATES, validate: true

  validates :what, presence: true
  validates :closed_reason, inclusion: { in: CLOSED_REASONS }, allow_nil: true
  # Only when made: a Follow-up outlives the Email or Interview it came from.
  validates :email, presence: true, if: :from_email?, on: :create
  validates :interview, presence: true, if: :from_interview?, on: :create

  scope :closed, -> { where.not(state: :open) }
  # Open and due before today.
  scope :overdue, ->(today = Date.current) { open.where(due_on: ...today) }
  # The owner's asks: a reply or a Deadline the other side is waiting on. Open ones pause the
  # Quiet period.
  scope :asks, -> { where(kind: ASK_KINDS) }
  # Closed because something happened: mail, an Interview, a Stage, or the owner. The backfill
  # rule closing an ask that was already old says nothing happened, so it doesn't count.
  scope :closed_by_events, -> { closed.where.not(closed_reason: "stale_backfill") }

  # An Own Follow-up the owner adds. Call on an Opportunity's follow_ups.
  def self.add_by_hand!(what:, due_on:)
    create!(kind: :own, source: :by_hand, what:, due_on:)
  end

  def closed? = !open?

  def ask? = ASK_KINDS.include?(kind)

  def overdue?(today = Date.current) = open? && due_on.present? && due_on < today

  # Where it sorts among open Follow-ups: soonest due first, undated ones last.
  def due_order = [ due_on ? 0 : 1, due_on&.jd.to_i, id ]

  def done! = close!(:done, reason: :by_hand)

  def not_needed! = close!(:not_needed, reason: :by_hand)

  # Closes an open Follow-up as done or not_needed. Returns nil when it was already closed.
  def close!(state, reason:, email: nil, at: Time.current)
    return unless open?

    update!(state:, closed_reason: reason.to_s, closed_by_email: email, closed_at: at)
    self
  end

  def reopen!(at: Time.current)
    update!(state: :open, closed_reason: nil, closed_by_email: nil, closed_at: nil, reopened_at: at)
  end
end
