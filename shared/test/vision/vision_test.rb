require "test_helper"

shared_dir = File.dirname File.dirname __dir__
$LOAD_PATH.unshift File.join(shared_dir, "output", "cloud", "vision_v1", "lib")
$LOAD_PATH.unshift File.join(shared_dir, "output", "cloud", "speech_v1", "lib")
require "google/cloud/vision/v1"
require "google/cloud/speech/v1"
require "gapic/grpc"

# These tests generally cover universe domain logic
class VisionTest < Minitest::Test
  def new_client
    Google::Cloud::Vision::V1::ImageAnnotator::Client.new do |config|
      config.credentials = :this_channel_is_insecure
      yield config if block_given?
    end
  end

  def new_rest_client
    Google::Cloud::Vision::V1::ImageAnnotator::Rest::Client.new do |config|
      config.credentials = :this_channel_is_insecure
      yield config if block_given?
    end
  end

  def endpoint_for client
    service_stub = client.instance_variable_get :@image_annotator_stub
    if service_stub.instance_of? ::Gapic::ServiceStub
      service_stub.endpoint
    else
      client_stub = service_stub.instance_variable_get :@client_stub
      client_stub.endpoint
    end
  end

  def test_default_ud_grpc
    client = new_client
    assert_equal "googleapis.com", client.universe_domain
    assert_equal "vision.googleapis.com", endpoint_for(client)
  end

  def test_default_ud_rest
    client = new_rest_client
    assert_equal "googleapis.com", client.universe_domain
    assert_equal "vision.googleapis.com", endpoint_for(client)
  end

  def test_configured_ud_grpc
    client = new_client do |config|
      config.universe_domain = "myuniverse1.com"
    end
    assert_equal "myuniverse1.com", client.universe_domain
    assert_equal "vision.myuniverse1.com", endpoint_for(client)
  end

  def test_configured_ud_rest
    client = new_rest_client do |config|
      config.universe_domain = "myuniverse2.com"
    end
    assert_equal "myuniverse2.com", client.universe_domain
    assert_equal "vision.myuniverse2.com", endpoint_for(client)
  end

  def test_env_ud_grpc
    ENV["GOOGLE_CLOUD_UNIVERSE_DOMAIN"] = "myuniverse3.com"
    client = new_client
    assert_equal "myuniverse3.com", client.universe_domain
    assert_equal "vision.myuniverse3.com", endpoint_for(client)
  ensure
    ENV["GOOGLE_CLOUD_UNIVERSE_DOMAIN"] = nil
  end

  def test_env_ud_rest
    ENV["GOOGLE_CLOUD_UNIVERSE_DOMAIN"] = "myuniverse4.com"
    client = new_rest_client
    assert_equal "myuniverse4.com", client.universe_domain
    assert_equal "vision.myuniverse4.com", endpoint_for(client)
  ensure
    ENV["GOOGLE_CLOUD_UNIVERSE_DOMAIN"] = nil
  end

  def test_custom_endpoint_grpc
    client = new_client do |config|
      config.universe_domain = "myuniverse5.com"
      config.endpoint = "custom-vision.myendpoint5.com"
    end
    assert_equal "myuniverse5.com", client.universe_domain
    assert_equal "custom-vision.myendpoint5.com", endpoint_for(client)
  end

  def test_custom_endpoint_rest
    client = new_rest_client do |config|
      config.universe_domain = "myuniverse6.com"
      config.endpoint = "custom-vision.myendpoint6.com"
    end
    assert_equal "myuniverse6.com", client.universe_domain
    assert_equal "custom-vision.myendpoint6.com", endpoint_for(client)
  end

  # Minimal BasicObject double mirroring Google::Cloud::Config (no #class or #instance_variable_get)
  class WrapperConfigDouble < BasicObject
    ATTRS = [
      :endpoint, :credentials, :scope, :lib_name, :lib_version,
      :interceptors, :timeout, :metadata, :retry_policy, :quota_project,
      :universe_domain
    ].freeze
    attr_accessor(*ATTRS)

    def respond_to? name
      ATTRS.include? name.to_sym
    end

    def nil?
      false
    end
  end

  # Minimal double mirroring a pre-universe wrapper config (defines endpoint, not universe_domain)
  class LegacyWrapperConfigDouble < BasicObject
    attr_accessor :endpoint

    def initialize endpoint:
      @endpoint = endpoint
    end

    def respond_to? name
      name.to_sym == :endpoint
    end

    def nil?
      false
    end
  end

  def reset_vision_configs
    [
      Google::Cloud::Vision::V1,
      Google::Cloud::Vision::V1::ImageAnnotator::Client,
      Google::Cloud::Vision::V1::ImageAnnotator::Rest::Client,
      Google::Cloud::Vision::V1::ImageAnnotator::Operations,
      Google::Cloud::Vision::V1::ImageAnnotator::Rest::Operations
    ].each do |target|
      target.instance_variable_set :@configure, nil
    end
  end

  def with_vision_wrapper_config
    reset_vision_configs
    wrapper_config = WrapperConfigDouble.new
    Google::Cloud::Vision.define_singleton_method(:configure) { wrapper_config }
    yield wrapper_config
  ensure
    if Google::Cloud::Vision.respond_to? :configure
      Google::Cloud::Vision.singleton_class.remove_method :configure
    end
    reset_vision_configs
  end

  def reset_speech_configs
    [
      Google::Cloud::Speech::V1::Speech::Client,
      Google::Cloud::Speech::V1::Speech::Operations
    ].each do |target|
      target.instance_variable_set :@configure, nil
    end
  end

  def with_speech_wrapper_config wrapper_config = WrapperConfigDouble.new
    reset_speech_configs
    Google::Cloud::Speech.define_singleton_method(:configure) { wrapper_config }
    yield wrapper_config
  ensure
    if Google::Cloud::Speech.respond_to? :configure
      Google::Cloud::Speech.singleton_class.remove_method :configure
    end
    reset_speech_configs
  end

  def new_vision_ops
    Google::Cloud::Vision::V1::ImageAnnotator::Operations.new do |config|
      config.credentials = :this_channel_is_insecure
      yield config if block_given?
    end
  end

  def new_vision_rest_ops
    Google::Cloud::Vision::V1::ImageAnnotator::Rest::Operations.new do |config|
      config.credentials = :this_channel_is_insecure
      yield config if block_given?
    end
  end

  def new_speech_ops
    Google::Cloud::Speech::V1::Speech::Operations.new do |config|
      config.credentials = :this_channel_is_insecure
      yield config if block_given?
    end
  end

  def rest_ops_client_stub ops
    ops.operations_stub.instance_variable_get :@client_stub
  end

  def test_operations_inherits_wrapper_config_grpc
    with_vision_wrapper_config do |wrapper|
      wrapper.universe_domain = "myuniverse.example"
      wrapper.endpoint = "custom-vision.myuniverse.example"
      wrapper.quota_project = "my-quota-project"
      wrapper.scope = ["https://www.googleapis.com/auth/cloud-platform"]
      wrapper.credentials = :this_channel_is_insecure

      assert_equal :this_channel_is_insecure, Google::Cloud::Vision::V1::ImageAnnotator::Operations.configure.credentials
      ops = new_vision_ops
      assert_equal "myuniverse.example", ops.universe_domain
      assert_equal "custom-vision.myuniverse.example", ops.operations_stub.endpoint
      assert_equal "my-quota-project", ops.instance_variable_get(:@quota_project_id)
      assert_equal ["https://www.googleapis.com/auth/cloud-platform"], ops.configure.scope

      wrapper.endpoint = nil
      derived_ops = new_vision_ops
      assert_equal "myuniverse.example", derived_ops.universe_domain
      assert_equal "vision.myuniverse.example", derived_ops.operations_stub.endpoint
    end
  end

  def test_operations_inherits_wrapper_config_rest
    with_vision_wrapper_config do |wrapper|
      wrapper.universe_domain = "myuniverse.example"
      wrapper.endpoint = "custom-vision.myuniverse.example"
      wrapper.quota_project = "my-quota-project"
      wrapper.scope = ["https://www.googleapis.com/auth/cloud-platform"]
      wrapper.credentials = :this_channel_is_insecure

      assert_equal :this_channel_is_insecure, Google::Cloud::Vision::V1::ImageAnnotator::Rest::Operations.configure.credentials
      rest_ops = new_vision_rest_ops
      client_stub = rest_ops_client_stub rest_ops
      assert_equal "myuniverse.example", rest_ops.configure.universe_domain
      assert_equal "myuniverse.example", client_stub.universe_domain
      assert_equal "custom-vision.myuniverse.example", client_stub.endpoint
      assert_equal "my-quota-project", rest_ops.instance_variable_get(:@quota_project_id)
      assert_equal ["https://www.googleapis.com/auth/cloud-platform"], rest_ops.configure.scope

      wrapper.endpoint = nil
      derived_rest_ops = new_vision_rest_ops
      derived_stub = rest_ops_client_stub derived_rest_ops
      assert_equal "myuniverse.example", derived_stub.universe_domain
      assert_equal "vision.myuniverse.example", derived_stub.endpoint
    end
  end

  def test_operations_overrides_and_dynamic_wrapper_updates
    with_vision_wrapper_config do |wrapper|
      # Initialize Operations.configure while wrapper is loaded but unconfigured.
      Google::Cloud::Vision::V1::ImageAnnotator::Operations.configure
      Google::Cloud::Vision::V1::ImageAnnotator::Rest::Operations.configure

      wrapper.universe_domain = "dynamic.myuniverse.example"
      wrapper.credentials = :this_channel_is_insecure

      grpc_ops = new_vision_ops
      assert_equal "dynamic.myuniverse.example", grpc_ops.universe_domain
      assert_equal "vision.dynamic.myuniverse.example", grpc_ops.operations_stub.endpoint

      rest_ops = new_vision_rest_ops
      assert_equal "dynamic.myuniverse.example", rest_ops_client_stub(rest_ops).universe_domain
      assert_equal "vision.dynamic.myuniverse.example", rest_ops_client_stub(rest_ops).endpoint

      # Per-instance block override takes precedence over wrapper config.
      grpc_instance = new_vision_ops do |config|
        config.universe_domain = "instance.myuniverse.example"
      end
      assert_equal "instance.myuniverse.example", grpc_instance.universe_domain
      assert_equal "vision.instance.myuniverse.example", grpc_instance.operations_stub.endpoint

      rest_instance = new_vision_rest_ops do |config|
        config.universe_domain = "instance.myuniverse.example"
      end
      assert_equal "instance.myuniverse.example", rest_ops_client_stub(rest_instance).universe_domain
      assert_equal "vision.instance.myuniverse.example", rest_ops_client_stub(rest_instance).endpoint

      # Class-level Operations.configure override takes precedence over wrapper config.
      Google::Cloud::Vision::V1::ImageAnnotator::Operations.configure do |config|
        config.universe_domain = "class.myuniverse.example"
      end
      Google::Cloud::Vision::V1::ImageAnnotator::Rest::Operations.configure do |config|
        config.universe_domain = "class.myuniverse.example"
      end

      grpc_class = new_vision_ops
      assert_equal "class.myuniverse.example", grpc_class.universe_domain

      rest_class = new_vision_rest_ops
      assert_equal "class.myuniverse.example", rest_ops_client_stub(rest_class).universe_domain
    end
  end

  def test_operations_isolated_from_client_configure_defaults
    with_vision_wrapper_config do |wrapper|
      wrapper.credentials = :this_channel_is_insecure
      retry_policy = { initial_delay: 1.0, max_delay: 5.0, multiplier: 2.0, retry_codes: [14] }

      Google::Cloud::Vision::V1::ImageAnnotator::Client.configure do |config|
        config.timeout = 42.0
        config.retry_policy = retry_policy
        config.universe_domain = "client-only.myuniverse.example"
      end
      Google::Cloud::Vision::V1::ImageAnnotator::Rest::Client.configure do |config|
        config.timeout = 42.0
        config.retry_policy = retry_policy
        config.universe_domain = "client-only.myuniverse.example"
      end

      # Operations.configure is a peer of Client.configure, not a child.
      grpc_ops = new_vision_ops
      assert_nil grpc_ops.configure.timeout
      assert_nil grpc_ops.configure.retry_policy
      assert_equal "googleapis.com", grpc_ops.universe_domain

      rest_ops = new_vision_rest_ops
      assert_nil rest_ops.configure.timeout
      assert_nil rest_ops.configure.retry_policy
      assert_equal "googleapis.com", rest_ops_client_stub(rest_ops).universe_domain

      client = new_client
      assert_nil client.operations_client.configure.timeout
      assert_nil client.operations_client.configure.retry_policy
      assert_equal "client-only.myuniverse.example", client.operations_client.universe_domain

      rest_client = new_rest_client
      assert_nil rest_client.operations_client.configure.timeout
      assert_nil rest_client.operations_client.configure.retry_policy
      assert_equal "client-only.myuniverse.example", rest_ops_client_stub(rest_client.operations_client).universe_domain
    end
  end

  def test_client_operations_client_inherits_wrapper_call_settings
    with_vision_wrapper_config do |wrapper|
      wrapper.credentials = :this_channel_is_insecure
      wrapper.timeout = 7.0
      wrapper.metadata = { "x-wrapper-header" => "1" }

      client = new_client
      assert_equal 7.0, client.operations_client.configure.timeout
      assert_equal({ "x-wrapper-header" => "1" }, client.operations_client.configure.metadata)

      rest_client = new_rest_client
      assert_equal 7.0, rest_client.operations_client.configure.timeout
      assert_equal({ "x-wrapper-header" => "1" }, rest_client.operations_client.configure.metadata)
    end
  end

  def test_direct_chain_operations_inherits_wrapper_config
    with_speech_wrapper_config do |wrapper|
      wrapper.universe_domain = "myuniverse.example"
      wrapper.quota_project = "my-quota-project"
      wrapper.credentials = :this_channel_is_insecure

      assert_equal :this_channel_is_insecure, Google::Cloud::Speech::V1::Speech::Operations.configure.credentials
      ops = new_speech_ops
      assert_equal "myuniverse.example", ops.universe_domain
      assert_equal "speech.myuniverse.example", ops.operations_stub.endpoint
      assert_equal "my-quota-project", ops.instance_variable_get(:@quota_project_id)
    end
  end

  def test_direct_chain_operations_skips_legacy_wrapper_without_universe_domain
    legacy_wrapper = LegacyWrapperConfigDouble.new endpoint: "speech.googleapis.com"
    with_speech_wrapper_config legacy_wrapper do
      ops = new_speech_ops do |config|
        config.universe_domain = "myuniverse.example"
      end
      assert_equal "myuniverse.example", ops.universe_domain
      assert_equal "speech.myuniverse.example", ops.operations_stub.endpoint

      ENV["GOOGLE_CLOUD_UNIVERSE_DOMAIN"] = "env.myuniverse.example"
      env_ops = new_speech_ops
      assert_equal "env.myuniverse.example", env_ops.universe_domain
      assert_equal "speech.env.myuniverse.example", env_ops.operations_stub.endpoint
    end
  ensure
    ENV["GOOGLE_CLOUD_UNIVERSE_DOMAIN"] = nil
  end
end
