# frozen_string_literal: true

# Copyright 2026 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     https://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

require "json"
require "rbconfig"
require "test_helper"
require "google/showcase/v1beta1/echo"
# Explicit: gapic-common loads GRPC::Core but not grpc/version.rb, so
# GRPC::VERSION is otherwise undefined.
require "grpc"

##
# Verifies that generated Ruby clients negotiate post-quantum hybrid key
# exchange by default, and pure post-quantum key exchange (ML-KEM-1024) when
# opted in via OPENSSL_CONF, with the Showcase server.
#
# Ruby never performs the key exchange itself: the gRPC transport delegates to
# the BoringSSL build vendored inside the grpc gem, and the REST transport
# delegates to the system OpenSSL that Net::HTTP is linked against. These tests
# therefore assert on what the server observed, using the TLS metadata that
# Showcase reflects back on every response:
#
#   x-showcase-tls-group                    the group that was negotiated
#   x-showcase-tls-client-supported-groups  everything the client offered
#
# Reflecting the server's view keeps the assertions free of any dependence on
# CRuby's internal OpenSSL object layout, which is not stable across releases
# or platforms.
#
class PqcTest < ShowcaseTest
  # Header carrying the key exchange group selected during the handshake.
  NEGOTIATED_GROUP_HEADER = "x-showcase-tls-group"

  # Header carrying every key exchange group the client offered in ClientHello.
  CLIENT_GROUPS_HEADER = "x-showcase-tls-client-supported-groups"

  # Substring shared by every hybrid post-quantum group name (X25519MLKEM768,
  # SecP256r1MLKEM768, ...). Matching on it rather than on one exact name keeps
  # the suite correct as TLS stacks change their preferred hybrid, and mirrors
  # the .NET conformance tests (googleapis/gax-dotnet#909). No classical group
  # name contains it, so unlike CLASSICAL_GROUP it cannot produce a false
  # substring match.
  PQC_GROUP_MARKER = "MLKEM"

  # The classical group expected once post-quantum groups are withdrawn.
  CLASSICAL_GROUP = "X25519"

  # IANA codepoints for X25519 and secp256r1. Passed to --tls-groups to strip
  # every post-quantum group from the server's preferences.
  CLASSICAL_ONLY_CODEPOINTS = "0x001d,0x0017"

  # Pure post-quantum ML-KEM-1024 group name and IANA codepoint (0x0202 / 514).
  # OpenSSL >= 3.5 implements MLKEM1024 but leaves it off by default; REST
  # applications opt in via OPENSSL_CONF (Groups = MLKEM1024).
  #
  # gRPC opt-in is not yet testable in Ruby: gRPC C-core supports selecting
  # groups via grpc_tls_credentials_options_set_key_exchange_groups
  # (GRPC_TLS_GROUP_MLKEM1024 since 1.85), but Ruby's ChannelCredentials only
  # binds grpc_ssl_credentials_create (which takes no TLS options), and its
  # vendored BoringSSL ignores OPENSSL_CONF. Only the negative default-rejection
  # case is therefore tested for gRPC.
  MLKEM1024_GROUP = "MLKEM1024"
  MLKEM1024_CODEPOINT = "0x0202"

  # Subprocess probe script that issues a single Echo REST call and prints the
  # response headers as JSON. Runs in a fresh interpreter so OPENSSL_CONF is
  # read during OpenSSL initialization.
  REST_PROBE_SCRIPT = <<~'RUBY'
    require "bundler/setup" if ENV["BUNDLE_GEMFILE"]
    require "json"
    require "google/showcase/v1beta1/echo"

    client = Google::Showcase::V1beta1::Echo::Rest::Client.new do |config|
      config.endpoint = ARGV[0]
      config.credentials = :this_channel_is_insecure
    end
    headers = nil
    response = client.echo(content: "pqc probe") do |_result, operation|
      headers = operation.underlying_op.headers
    end
    raise "unexpected echo response: #{response.content.inspect}" unless response.content == "pqc probe"
    puts JSON.generate(headers.to_h)
  RUBY

  # grpc 1.83 is the first release whose vendored BoringSSL offers X25519MLKEM768.
  MINIMUM_GRPC_VERSION = Gem::Version.new "1.83.0"

  # ML-KEM, and therefore X25519MLKEM768, first shipped in OpenSSL 3.5. Ruby's
  # openssl gem is only a binding, so REST post-quantum support is a property
  # of the host rather than of any gem we can pin.
  MINIMUM_REST_OPENSSL_VERSION = Gem::Version.new "3.5.0"

  # Set by CI on jobs whose image is guaranteed to provide OpenSSL >= 3.5. It
  # does not change which outcome the REST test expects - host capability
  # decides that - it only asserts that the capability is actually there, so a
  # base-image regression fails loudly instead of silently turning the REST test
  # into a classical-only check.
  REQUIRE_REST_PQC = ENV["SHOWCASE_REQUIRE_REST_PQC"] == "1"

  # Whether the host can perform post-quantum key exchange over REST at all, and
  # therefore which outcome the REST test expects: a post-quantum group when
  # true, CLASSICAL_GROUP when false.
  REST_OPENSSL_SUPPORTS_PQC =
    Gem::Version.new(OpenSSL::OPENSSL_LIBRARY_VERSION.split[1]) >= MINIMUM_REST_OPENSSL_VERSION

  def test_grpc_negotiates_post_quantum_key_exchange
    assert_grpc_pqc_capable
    headers = grpc_tls_headers new_echo_client

    assert_advertises_pqc headers, "gRPC"
    assert_negotiated_pqc headers, "gRPC"
  end

  def test_rest_negotiates_post_quantum_key_exchange
    headers = rest_tls_headers new_echo_rest_client

    assert_rest_key_exchange headers
  end

  def test_grpc_falls_back_to_classical_key_exchange
    assert_grpc_pqc_capable
    with_showcase_tls_groups CLASSICAL_ONLY_CODEPOINTS do |port, ca_path|
      headers = grpc_tls_headers grpc_echo_client_for(port, ca_path)

      # Negotiating X25519 alone proves nothing: a client that had lost
      # post-quantum support entirely would produce the same result. What is
      # being tested is that a PQC-capable client still interoperates with a
      # classical-only server.
      assert_advertises_pqc headers, "gRPC"
      assert_equal CLASSICAL_GROUP, headers[NEGOTIATED_GROUP_HEADER],
                   "gRPC client failed to fall back to classical key exchange"
    end
  end

  def test_rest_falls_back_to_classical_key_exchange
    with_showcase_tls_groups CLASSICAL_ONLY_CODEPOINTS do |port|
      headers = rest_tls_headers rest_echo_client_for(port)

      # Same reasoning as the gRPC case, but only checkable where the host
      # OpenSSL implements ML-KEM at all; below 3.5 the client has no
      # post-quantum group to withhold, so there is no fallback to observe.
      assert_advertises_pqc headers, "REST" if REST_OPENSSL_SUPPORTS_PQC
      assert_equal CLASSICAL_GROUP, headers[NEGOTIATED_GROUP_HEADER],
                   "REST client failed to fall back to classical key exchange"
    end
  end

  def test_grpc_rejects_mlkem1024_without_opt_in
    assert_grpc_pqc_capable
    with_showcase_tls_groups MLKEM1024_CODEPOINT do |port, ca_path|
      error = assert_raises ::GRPC::Unavailable do
        grpc_echo_client_for(port, ca_path).echo content: "pqc probe"
      end
      assert_match(/handshake/i, error.message,
                   "Expected TLS handshake failure against ML-KEM-1024-only server without opt-in")
    end
  end

  def test_rest_rejects_mlkem1024_without_opt_in
    with_showcase_tls_groups MLKEM1024_CODEPOINT do |port|
      error = assert_raises ::Gapic::Rest::Error do
        rest_echo_client_for(port).echo content: "pqc probe"
      end
      assert_match(/handshake/i, error.message,
                   "Expected TLS handshake failure against ML-KEM-1024-only server without opt-in")
    end
  end

  def test_rest_negotiates_mlkem1024_with_opt_in
    assert_rest_pqc_capable
    skip "ML-KEM-1024 requires OpenSSL >= #{MINIMUM_REST_OPENSSL_VERSION}" unless REST_OPENSSL_SUPPORTS_PQC

    with_showcase_tls_groups MLKEM1024_CODEPOINT do |port, ca_path|
      headers = rest_tls_headers_with_openssl_groups port, ca_path, MLKEM1024_GROUP

      assert_includes offered_groups(headers), MLKEM1024_GROUP,
                      "REST client with OPENSSL_CONF opt-in did not advertise #{MLKEM1024_GROUP}"
      assert_equal MLKEM1024_GROUP, headers[NEGOTIATED_GROUP_HEADER],
                   "REST client with OPENSSL_CONF opt-in failed to negotiate #{MLKEM1024_GROUP}"
    end
  end

  private

  ##
  # Fails if the grpc gem predates the vendored BoringSSL that added
  # post-quantum key exchange. Nothing here pins grpc - it arrives through
  # gapic-common - so without this a downgrade looks like a protocol bug rather
  # than a dependency one.
  #
  # @return [void]
  def assert_grpc_pqc_capable
    assert_operator Gem::Version.new(GRPC::VERSION), :>=, MINIMUM_GRPC_VERSION,
                    "grpc #{GRPC::VERSION} predates #{MINIMUM_GRPC_VERSION}, where the " \
                    "vendored BoringSSL gained X25519MLKEM768"
  end

  ##
  # Whether a TLS group name denotes a hybrid post-quantum key exchange.
  #
  # @param group [String, nil]
  # @return [Boolean]
  def pqc_group? group
    group.to_s.upcase.include? PQC_GROUP_MARKER
  end

  ##
  # Asserts the client offered at least one post-quantum group in its
  # ClientHello. Checked before the negotiated group so that a failure
  # distinguishes a client that never offered PQC from a server that declined it.
  #
  # @param headers [Hash{String=>String}]
  # @param transport [String] Label used in failure messages.
  # @return [void]
  def assert_advertises_pqc headers, transport
    offered = offered_groups headers
    assert offered.any? { |group| pqc_group? group },
           "#{transport} client did not advertise a post-quantum group in its " \
           "ClientHello (offered: #{offered.join ', '})"
  end

  ##
  # Asserts the server negotiated a post-quantum group.
  #
  # @param headers [Hash{String=>String}]
  # @param transport [String] Label used in failure messages.
  # @return [void]
  def assert_negotiated_pqc headers, transport
    negotiated = headers[NEGOTIATED_GROUP_HEADER]
    assert pqc_group?(negotiated),
           "#{transport} negotiated #{negotiated}, not a post-quantum group"
  end

  ##
  # Issues an Echo RPC and returns the TLS metadata the server attached to the
  # response headers, downcased for case-insensitive lookup.
  #
  # @param client [Google::Showcase::V1beta1::Echo::Client]
  # @return [Hash{String=>String}]
  def grpc_tls_headers client
    metadata = nil
    response = client.echo(content: "pqc probe") do |_result, operation|
      metadata = operation.metadata
    end

    assert_equal "pqc probe", response.content
    normalize_headers metadata
  end

  ##
  # Issues an Echo REST call and returns the TLS metadata the server attached
  # to the HTTP response headers, downcased for case-insensitive lookup.
  #
  # @param client [Google::Showcase::V1beta1::Echo::Rest::Client]
  # @return [Hash{String=>String}]
  def rest_tls_headers client
    headers = nil
    response = client.echo(content: "pqc probe") do |_result, operation|
      headers = operation.underlying_op.headers
    end

    assert_equal "pqc probe", response.content
    normalize_headers headers
  end

  ##
  # Runs an Echo REST call in an isolated Ruby subprocess configured with
  # OPENSSL_CONF requesting the given TLS key exchange groups, and returns the
  # server-observed TLS metadata headers.
  #
  # OpenSSL reads OPENSSL_CONF once when libcrypto initializes, so opting into
  # ML-KEM-1024 requires a fresh process with OPENSSL_CONF set before OpenSSL
  # loads.
  #
  # @param port [Integer]
  # @param ca_path [String] CA certificate minted by the Showcase server.
  # @param groups [String] OpenSSL Groups value (e.g. "MLKEM1024").
  # @return [Hash{String=>String}]
  def rest_tls_headers_with_openssl_groups port, ca_path, groups
    lib_dir = File.join ShowcaseTest.instance_variable_get(:@showcase_library), "lib"
    Dir.mktmpdir "pqc-openssl-" do |dir|
      conf_path = write_openssl_groups_conf dir, groups
      env = { "OPENSSL_CONF" => conf_path, "SSL_CERT_FILE" => ca_path }
      stdout, stderr, status = Open3.capture3(
        env, RbConfig.ruby, "-I", lib_dir, "-e", REST_PROBE_SCRIPT, "https://localhost:#{port}"
      )
      assert status.success?, "REST probe subprocess failed (status #{status.exitstatus}): #{stderr}"
      normalize_headers JSON.parse(stdout)
    end
  end

  ##
  # Writes a minimal OpenSSL configuration file enabling the requested TLS
  # key exchange groups in the system_default SSL section.
  #
  # @param dir [String] Temporary directory for the config file.
  # @param groups [String] OpenSSL Groups value (e.g. "MLKEM1024").
  # @return [String] Path to the written OpenSSL config file.
  def write_openssl_groups_conf dir, groups
    conf_path = File.join dir, "openssl.cnf"
    File.write conf_path, <<~CONF
      openssl_conf = openssl_init

      [openssl_init]
      ssl_conf = ssl_sect

      [ssl_sect]
      system_default = system_default_sect

      [system_default_sect]
      Groups = #{groups}
    CONF
    conf_path
  end

  ##
  # Flattens gRPC metadata and Faraday headers into a single case-insensitive
  # string map, asserting that the TLS metadata is present at all. Absent
  # headers mean the request never traversed TLS, which would silently turn
  # every assertion below into a no-op.
  #
  # @param raw [Hash, nil]
  # @return [Hash{String=>String}]
  def normalize_headers raw
    refute_nil raw, "no response metadata was captured"
    headers = raw.to_h { |key, value| [key.to_s.downcase, Array(value).join(",")] }

    [NEGOTIATED_GROUP_HEADER, CLIENT_GROUPS_HEADER].each do |header|
      refute_nil headers[header],
                 "showcase did not report #{header}; the connection was not TLS"
    end
    headers
  end

  ##
  # The key exchange groups the client advertised, as a list.
  #
  # Membership must be tested against the split list, never the raw header
  # string: CLASSICAL_GROUP ("X25519") is a substring of X25519MLKEM768, so
  # String#include? would report a match for a group the client never offered.
  #
  # @param headers [Hash{String=>String}]
  # @return [Array<String>]
  def offered_groups headers
    headers[CLIENT_GROUPS_HEADER].split(",").map(&:strip)
  end

  ##
  # Fails when SHOWCASE_REQUIRE_REST_PQC is set on a host whose OpenSSL predates
  # ML-KEM support, preventing a base-image regression from silently downgrading
  # REST PQC assertions.
  #
  # @return [void]
  def assert_rest_pqc_capable
    return unless REQUIRE_REST_PQC

    assert REST_OPENSSL_SUPPORTS_PQC,
           "SHOWCASE_REQUIRE_REST_PQC is set but the host provides " \
           "#{OpenSSL::OPENSSL_LIBRARY_VERSION}; post-quantum key exchange " \
           "requires OpenSSL >= #{MINIMUM_REST_OPENSSL_VERSION}"
  end

  ##
  # Asserts on the key exchange the server negotiated for a REST call.
  #
  # The gRPC transport carries its own BoringSSL inside the grpc gem, so it can
  # be held to post-quantum key exchange unconditionally. REST cannot: it
  # delegates to the host's OpenSSL, and ML-KEM only exists from OpenSSL 3.5
  # onward. Rather than skipping on older hosts, which would leave REST
  # unverified on the stock GitHub Actions runner, the expected outcome follows
  # from the host: a post-quantum group on OpenSSL >= 3.5, CLASSICAL_GROUP below
  # it. Either way exactly one outcome passes.
  #
  # @param headers [Hash{String=>String}]
  # @return [void]
  def assert_rest_key_exchange headers
    assert_rest_pqc_capable

    if REST_OPENSSL_SUPPORTS_PQC
      assert_advertises_pqc headers, "REST"
      assert_negotiated_pqc headers, "REST"
    else
      assert_equal CLASSICAL_GROUP, headers[NEGOTIATED_GROUP_HEADER],
                   "REST on #{OpenSSL::OPENSSL_LIBRARY_VERSION} should negotiate " \
                   "#{CLASSICAL_GROUP}"
    end
  end
end
