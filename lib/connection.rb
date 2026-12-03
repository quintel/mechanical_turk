require 'rubygems'
require 'yaml'
require 'httparty'

require_relative 'api_response'

module Turk

class Connection

  SERVER_ADDRESS = ENV['SERVER'] || YAML.load_file(File.expand_path('../../config.yml', __FILE__))['server_addr'] rescue "https://beta.engine.energytransitionmodel.com"

  include HTTParty
  base_uri SERVER_ADDRESS + '/api/v3/scenarios'
  # etlauncher signs its local certificate with mkcert, whose CA Ruby does not trust by default
  ssl_ca_file "#{`mkcert -CAROOT`.chomp}/rootCA.pem" if SERVER_ADDRESS.include?('.local.energytransitionmodel.com')
  headers "User-Agent" => "mechanical turk", "Content-length" => "0"

  attr_accessor :api_session_id, :scenario, :settings

  def initialize(scenario = nil, settings = nil)
    @scenario = scenario
    @settings = settings
    @autobalance = settings.delete(:autobalance) if settings
  end

  def fetch_session_id
    request_params = {source: "Mechanical Turk"}
    request_params.merge!(@settings) if @settings
    response = self.class.post ".json", query: { scenario: request_params }
    body = Turk::ApiResponse.json!(response)

    if body["id"].is_a?(Integer)
      @api_session_id = body["id"]
    else
      raise(MissingID, "Error fetching api_session_id. Got response:\n\n #{body.inspect}")
    end
  end

  def results
    execute!(scenario.current_inputs)
  end

  def previous_results
    execute!(scenario.previous_inputs)
  end

  # Returns the input's attributes (min, max, default, unit, ...) for this
  # scenario's dataset, e.g. input("capacity_of_energy_power_wind_turbine_inland")
  def input(key)
    session_id = api_session_id || fetch_session_id
    response = self.class.get("/#{session_id}/inputs/#{key}.json")
    raise(Turk::MissingReponse, response) unless response.code == 200

    response.parsed_response
  end

#######
private
#######

  def execute!(inputs = nil)
    return [] if scenario.queries.nil? || scenario.queries.empty?
    gqueries = Turk::ApiResponse.json!(get_response(inputs))["gqueries"]
    raise(Turk::MissingReponse, gqueries.inspect) unless gqueries.is_a?(Hash)
    raise Turk::MissingQuery if gqueries.any?{|key, attr|key == "unknown"}
    gqueries
  end

  def get_response(inputs = nil)
    session_id = api_session_id || fetch_session_id
    url = "/#{session_id}.json"
    request_params = {
      gqueries: scenario.queries,
      source: "Mechanical Turk",
      scenario: {}
    }

    if @settings.fetch(:reset, true)
      request_params[:reset] = true
    end

    request_params[:autobalance] = true if @autobalance
    request_params[:scenario][:user_values] = inputs if inputs
    self.class.put(url, query: request_params)
  end

end

end
