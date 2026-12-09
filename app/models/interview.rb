# One conversation within an Opportunity. A proposed Interview has no time yet; a reschedule
# moves the same Interview, which keeps the times it was moved from in earlier_starts_at.
class Interview < ApplicationRecord
  KINDS = { phone_screen: "phone_screen", technical: "technical", onsite: "onsite", other: "other" }.freeze
  DEFAULT_DURATION = 1.hour

  STATUSES = { proposed: "proposed", scheduled: "scheduled", cancelled: "cancelled", done: "done" }.freeze

  belongs_to :opportunity
  has_many :interview_contacts, dependent: :destroy
  has_many :contacts, through: :interview_contacts
  has_many :interviewer_briefs, dependent: :delete_all
  has_many :flags, as: :record, dependent: :destroy
  # Its Prep and Thank-you. They stay, closed, in the Opportunity's timeline if it goes.
  has_many :follow_ups, dependent: :nullify

  enum :kind, KINDS, validate: true
  enum :status, STATUSES, validate: true

  validates :starts_at, absence: { message: "must be blank while the Interview is proposed" }, if: :proposed?
  validates :starts_at, presence: true, if: -> { scheduled? || done? }
  validate :time_zone_is_known
  validates :duration_minutes, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true

  before_save :keep_earlier_time, if: -> { will_save_change_to_starts_at? && starts_at_in_database }
  after_update :close_follow_ups!, if: -> { saved_change_to_status?(to: "cancelled") }

  scope :open_status, -> { where(status: %w[proposed scheduled]) }
  # A Round is an Interview that is not cancelled.
  scope :rounds, -> { where.not(status: :cancelled) }
  scope :upcoming, -> { scheduled.where(starts_at: Time.current..).order(:starts_at) }
  # Proposed or scheduled, with no time yet or one still ahead, of an open Opportunity not merged
  # away: those not yet past or closed.
  scope :ahead_on_open_opportunities, lambda {
    open_status.where(starts_at: nil).or(open_status.where(starts_at: Time.current..))
               .joins(:opportunity).merge(Opportunity.open_stage.unmerged)
  }

  # A scheduled Interview whose end has passed took place: it is done. An invite or Email that
  # moves it later schedules it again.
  def self.finish_past!(now: Time.current)
    scheduled.where(starts_at: ..now).find_each do |interview|
      interview.update!(status: :done) if (interview.ends_at || interview.starts_at + DEFAULT_DURATION) <= now
    end
  end

  # Proposed or scheduled (open_status): still to take place.
  def open? = proposed? || scheduled?

  # The start time in the zone it was given in.
  def local_starts_at
    return unless starts_at

    time_zone.present? ? starts_at.in_time_zone(time_zone) : starts_at
  end

  # The times it was moved from, oldest first, as Times.
  def earlier_times
    earlier_starts_at.map { Time.iso8601(_1) }
  end

  # Whether it has held this time, now or before.
  def held_time?(time)
    time.present? && (starts_at == time || earlier_times.include?(time))
  end

  # Adds a time it once held, other than its current one.
  def add_earlier_time(time)
    return if time.nil? || held_time?(time)

    self.earlier_starts_at = (earlier_starts_at + [ time.utc.iso8601 ]).sort
  end

  def ends_at
    starts_at + duration_minutes.minutes if starts_at && duration_minutes
  end

  # A calendar event for the owner to add by hand (release one has no calendar sync). Keeps the
  # invite's UID when there was one, so the event replaces the invite rather than doubling it.
  def to_ics
    raise ArgumentError, "a proposed Interview has no time yet" unless starts_at

    calendar = Icalendar::Calendar.new
    calendar.prodid = "-//Interview Tracker//EN"
    calendar.event do |event|
      event.uid = calendar_uid.presence || "interview-#{id}@interview-tracker.localhost"
      event.dtstart = Icalendar::Values::DateTime.new(starts_at.utc, "tzid" => "UTC")
      event.dtend = Icalendar::Values::DateTime.new((ends_at || starts_at + DEFAULT_DURATION).utc, "tzid" => "UTC")
      event.summary = "#{kind.humanize} interview · #{opportunity.display_name}"
      event.description = [ opportunity.role_title, notes ].compact_blank.join("\n\n")
    end
    calendar.to_ical
  end

  private

  def keep_earlier_time
    add_earlier_time(starts_at_in_database)
  end

  # A cancellation closes its open Prep and Thank-you, even ones the owner reopened before it.
  def close_follow_ups!
    follow_ups.open.each { _1.close!(:not_needed, reason: :interview_cancelled) }
  end

  def time_zone_is_known
    return if time_zone.blank? || ActiveSupport::TimeZone[time_zone]

    errors.add(:time_zone, "is not a known time zone")
  end
end
