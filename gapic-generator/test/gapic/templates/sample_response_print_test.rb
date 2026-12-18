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

require "test_helper"
require_relative "../../../templates/default/helpers/default_helper"

##
# Tests for the sample response print partial, which renders a sample
# configuration's "print" entry as a Ruby puts statement.
#
class SampleResponsePrintTest < Minitest::Test
  TEMPLATES_PATH = File.expand_path "../../../templates/default", __dir__

  def test_format_without_special_characters
    assert_equal "puts \"Garbage: \#{garbage.name}\"\n",
                 render_print(["Garbage: %s", "garbage.name"])
  end

  def test_multiple_placeholders_and_response_substitution
    assert_equal "puts \"\#{metadata_name} = \#{response.name}\"\n",
                 render_print(["%s = %s", "metadata_name", "$resp.name"])
  end

  def test_double_quotes_are_escaped
    assert_equal "puts \"Garbage \\\"\#{garbage.name}\\\" here\"\n",
                 render_print(['Garbage "%s" here', "garbage.name"])
  end

  def test_backslashes_are_escaped
    assert_equal "puts \"Garbage: \#{garbage.name} C:\\\\\"\n",
                 render_print(["Garbage: %s C:\\", "garbage.name"])
  end

  def test_interpolation_markers_are_escaped
    assert_equal "puts \"Garbage: \\\#{oops} \\\#$oops \\\#@oops \#{garbage.name}\"\n",
                 render_print(["Garbage: \#{oops} \#$oops \#@oops %s", "garbage.name"])
  end

  def test_control_characters_are_escaped
    assert_equal "puts \"Garbage:\\n\\t\#{garbage.name}\"\n",
                 render_print(["Garbage:\n\t%s", "garbage.name"])
  end

  private

  def render_print values
    controller.render_to_string(
      partial: "service/client/method/docs/sample_response/print",
      formats: :text,
      locals: { values: values }
    )
  end

  def controller
    @controller ||= Class.new(ActionController::Base).new.tap do |c|
      c.prepend_view_path TEMPLATES_PATH
      c.class.helper DefaultHelper
    end
  end
end
