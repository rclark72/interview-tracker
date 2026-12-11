# Undo on a Merge in the history of the record that carried on: splits the two apart again and
# answers its Flag, if it has one (Merge#undo!).
class Merges::UndosController < ApplicationController
  def create
    Merge.find(params[:merge_id]).undo!
    redirect_back_or_to root_path, notice: "Undone."
  rescue Flag::CannotUndo => error
    redirect_back_or_to root_path, alert: "Can't undo: #{error.message}."
  end
end
