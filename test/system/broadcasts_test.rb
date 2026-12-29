require "application_system_test_case"

class BroadcastsTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper
  extend Turbo::Streams::StreamName

  test "Message broadcasts Turbo Streams" do
    visit messages_path

    assert_broadcasts_text "Message 1", to: :messages do |text, target|
      Message.create(content: text).broadcast_append_to(target)
    end
  end

  test "Message broadcasts with html: render option" do
    visit messages_path

    assert_broadcasts_text "Hello, with html: option", to: :messages do |text, target|
      Message.create(content: "Ignored").broadcast_append_to(target, html: text)
    end
  end

  test "Message broadcasts with renderable: render option" do
    visit messages_path

    assert_broadcasts_text "Test message", to: :messages do |text, target|
      Message.create(content: "Ignored").broadcast_append_to(target, renderable: MessageComponent.new(text))
    end
  end

  test "Does not render the layout twice when passed a component" do
    visit messages_path

    Message.create(content: "Ignored").broadcast_append_to(:messages, renderable: MessageComponent.new("test"))

    assert_selector("title", count: 1, visible: false, text: "Dummy")
  end

  test "Message broadcasts with extra attributes to turbo stream tag" do
    visit messages_path

    assert_broadcasts_text "Message 1", to: :messages do |text, target|
      Message.create(content: text).broadcast_action_to(target, action: :append, attributes: { "data-foo": "bar" })
    end
  end

  test "Message broadcasts with correct extra attributes to turbo stream tag" do
    visit messages_path

    assert_forwards_turbo_stream_tag_attribute attr_key: "data-foo", attr_value: "bar", to: :messages do |attr_key, attr_value, target|
      Message.create(content: text).broadcast_action_to(target, action: :test, attributes: { attr_key => attr_value })
    end
  end

  test "Message broadcasts with no rendering" do
    visit messages_path

    assert_forwards_turbo_stream_tag_attribute attr_key: "data-foo", attr_value: "bar", to: :messages do |attr_key, attr_value, target|
      Message.create(content: text).broadcast_action_to(target, action: :test, render: false, partial: "non_existant", attributes: { attr_key => attr_value })
    end
  end

  test "Message broadcasts later with extra attributes to turbo stream tag" do
    visit messages_path

    perform_enqueued_jobs do
      assert_broadcasts_text "Message 1", to: :messages do |text, target|
        Message.create(content: text).broadcast_action_later_to(target, action: :append, attributes: { "data-foo": "bar" })
      end
    end
  end


  test "Message broadcasts later with correct extra attributes to turbo stream tag" do
    visit messages_path

    perform_enqueued_jobs do
      assert_forwards_turbo_stream_tag_attribute attr_key: "data-foo", attr_value: "bar", to: :messages do |attr_key, attr_value, target|
        Message.create(content: text).broadcast_action_later_to(target, action: :test, attributes: { attr_key => attr_value })
      end
    end
  end

  test "Message broadcasts later with no rendering" do
    visit messages_path

    perform_enqueued_jobs do
      assert_forwards_turbo_stream_tag_attribute attr_key: "data-foo", attr_value: "bar", to: :messages do |attr_key, attr_value, target|
        Message.create(content: text).broadcast_action_to(target, action: :test, render: false, partial: "non_existant", attributes: { attr_key => attr_value })
      end
    end
  end

  test "Users::Profile broadcasts Turbo Streams" do
    visit users_profiles_path

    assert_broadcasts_text "Profile 1", to: :users_profiles do |text, target|
      Users::Profile.new(id: 1, name: text).broadcast_append_to(target)
    end
  end

  test "passing extra parameters to channel" do
    visit section_messages_path

    assert_broadcasts_text "In a section", to: :messages do |text|
      Message.create(content: text).broadcast_append_to(:important_messages)
    end
  end

  test "the turbo-cable-stream-source observes attribute changes" do
    original, broadcasted = Message.create! [{ content: "original content" }, { content: "broadcasted content" }]

    visit message_path(original)
    reconnect_cable_stream_source from: original, to: broadcasted

    assert_text original.content
    assert_broadcasts_text broadcasted.content, to: dom_id(original) do
      broadcasted.broadcast_update target: dom_id(original)
    end
    assert_no_text original.content
  end

  test "the turbo-cable-stream-source stays connected through a morph refresh" do
    message = Message.create!(content: "original content")

    visit message_path(message)
    assert_turbo_cable_stream_source message, connected: true

    message.update!(content: "refreshed content")
    message.broadcast_refresh

    assert_text message.content
    assert_turbo_cable_stream_source message, connected: true
  end

  test "the turbo-cable-stream-source dispatches turbo:cable-stream-source-connected once it can receive broadcasts" do
    visit articles_path
    record_cable_stream_source_events
    execute_script "Turbo.visit(arguments[0])", messages_path

    assert_cable_stream_source_events ["connected", { "reconnected" => false }]
    assert_broadcasts_text "Message 1", to: :messages do |text, target|
      Message.create(content: text).broadcast_append_to(target)
    end
  end

  test "the turbo-cable-stream-source dispatches events when its stream changes" do
    original, other = Message.create! [{ content: "original content" }, { content: "other content" }]

    visit message_path(original)
    record_cable_stream_source_events
    reconnect_cable_stream_source from: original, to: other

    assert_cable_stream_source_events ["disconnected", nil], ["connected", { "reconnected" => false }]
  end

  test "every turbo-cable-stream-source dispatches events when the Web Socket drops and reopens" do
    visit messages_path
    append_cable_stream_source "other"
    assert_turbo_cable_stream_source count: 2, connected: true
    record_cable_stream_source_events
    reopen_cable_connection

    assert_cable_stream_source_events(
      ["disconnected", nil], ["disconnected", nil],
      ["connected", { "reconnected" => true }], ["connected", { "reconnected" => true }]
    )
  end

  test "the turbo-cable-stream-source dispatches turbo:cable-stream-source-disconnected to itself when removed" do
    visit messages_path
    record_cable_stream_source_events on: "turbo-cable-stream-source"
    execute_script "document.querySelector('turbo-cable-stream-source').remove()"

    assert_cable_stream_source_events ["disconnected", nil]
  end

  test "the turbo-cable-stream-source does not dispatch events when removed before it connects" do
    visit articles_path
    record_cable_stream_source_events
    execute_script <<~JS, Turbo::StreamsChannel.signed_stream_name("messages")
      const source = document.createElement("turbo-cable-stream-source")
      source.setAttribute("channel", "Turbo::StreamsChannel")
      source.setAttribute("signed-stream-name", arguments[0])
      source.addEventListener("turbo:cable-stream-source-disconnected", () => window.cableStreamSourceEvents.push("unexpected"))
      document.body.append(source)
      source.remove()
    JS

    assert_cable_stream_source_events
  end

  private

  def record_cable_stream_source_events(on: "html")
    execute_script <<~JS, on
      window.cableStreamSourceEvents = []
      for (const name of ["connected", "disconnected"]) {
        document.querySelector(arguments[0]).addEventListener(`turbo:cable-stream-source-${name}`, ({ target, detail }) => {
          if (target.hasAttribute("connected") !== (name === "connected")) throw new Error("[connected] is out of sync")
          window.cableStreamSourceEvents.push([name, detail])
        })
      }
    JS
  end

  def assert_cable_stream_source_events(*expected)
    page.document.synchronize do
      actual = evaluate_script("window.cableStreamSourceEvents")
      raise Capybara::ExpectationNotMet, "expected #{expected}, got #{actual}" unless actual == expected
    end

    assert_equal expected, evaluate_script("window.cableStreamSourceEvents")
  end

  def append_cable_stream_source(streamable)
    execute_script <<~JS, Turbo::StreamsChannel.signed_stream_name(streamable)
      const source = document.querySelector("turbo-cable-stream-source").cloneNode()
      source.removeAttribute("connected")
      source.setAttribute("signed-stream-name", arguments[0])
      document.body.append(source)
    JS
  end

  def reopen_cable_connection
    execute_script <<~JS
      import("@hotwired/turbo-rails")
        .then(({ cable }) => cable.getConsumer())
        .then(({ connection }) => connection.reopen())
    JS
  end

  def reconnect_cable_stream_source(from:, to:)
    cable_stream_source = find(:turbo_cable_stream_source, signed_stream_name: from)

    cable_stream_source.execute_script <<~JS, Turbo::StreamsChannel.signed_stream_name(to)
      this.setAttribute("signed-stream-name", arguments[0])
    JS
  end

  def assert_broadcasts_text(text, to:, &block)
    within(:element, id: to) { assert_no_text text }

    [text, to].yield_self(&block)

    within(:element, id: to) { assert_text text }
  end

  def assert_forwards_turbo_stream_tag_attribute(attr_key:, attr_value:, to:, &block)
    execute_script(<<~SCRIPT)
      Turbo.StreamActions.test = function () {
        const attribute = this.getAttribute('#{attr_key}')

        document.getElementById('#{to}').innerHTML = attribute
      }
    SCRIPT

    within(:element, id: to) { assert_no_text attr_value }

    [attr_key, attr_value, to].yield_self(&block)

    within(:element, id: to) { assert_text attr_value }
  end
end
