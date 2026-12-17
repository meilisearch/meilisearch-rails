require 'support/async_helper'
require 'support/models/book'
require 'support/models/movie'
require 'support/models/people'
require 'support/models/post'
require 'support/models/restaurant'
require 'support/models/specialty_models'
require 'support/models/song'
require 'support/models/color'

describe Meilisearch::Rails::IndexSettings do
  describe 'attribute' do
    context 'when passed a block' do
      it 'uses the block to determine attribute\'s value' do
        m = Namespaced::Model.new(another_private_value: 2)
        attributes = Namespaced::Model.meilisearch_settings.build_document_attributes(m)
        expect(attributes).to include('customAttr' => 42, 'myid' => m.id)
      end
    end
  end

  describe 'add_attribute' do
    context 'with a symbol' do
      it 'calls method for new attribute' do
        TestUtil.reset_people!

        People.create(first_name: 'Jane', last_name: 'Doe', card_number: 75_801_887)
        AsyncHelper.wait_for_pending_tasks(index_uids: [People.index_uid])

        result = People.raw_search('Jane')
        expect(result['hits'][0]['full_name']).to eq('Jane Doe')
      end
    end
  end

  describe 'faceting' do
    it 'respects max values per facet' do
      TestUtil.reset_books!

      4.times do
        Book.create! name: Faker::Book.title, author: Faker::Book.author,
                     genre: Faker::Book.unique.genre
      end

      genres = Book.distinct.pluck(:genre)

      results = Book.search('', { facets: ['genre'] })

      expect(genres.size).to be > 3
      expect(results.facets_distribution['genre'].size).to eq(3)
    end
  end

  describe 'typo_tolerance' do
    it 'does not return any record with type when disabled' do
      TestUtil.reset_movies!

      Movie.create(title: 'Harry Potter')

      expect(Movie.search('harry pottr', matching_strategy: 'all')).to be_empty
    end

    it 'searches with one typo min size' do
      TestUtil.reset_books!

      Book.create! name: 'The Lord of the Rings', author: 'me', premium: false, released: true
      results = Book.search('Lrod')
      expect(results).to be_empty

      results = Book.search('Rnigs')
      expect(results).to be_one
    end

    it 'searches with two typo min size' do
      TestUtil.reset_books!

      Book.create! name: 'Dracula', author: 'me', premium: false, released: true
      results = Book.search('Darclua')
      expect(results).to be_empty

      Book.create! name: 'Frankenstein', author: 'me', premium: false, released: true
      results = Book.search('Farnkenstien')
      expect(results).to be_one
    end
  end

  describe 'attributes_to_crop' do
    before(:all) do
      10.times do
        Restaurant.create(
          name: Faker::Restaurant.name,
          kind: Faker::Restaurant.type,
          description: Faker::Restaurant.description
        )
      end

      Restaurant.reindex!(Meilisearch::Rails::IndexSettings::DEFAULT_BATCH_SIZE, true)
    end

    it 'includes _formatted object' do
      results = Restaurant.search('')
      raw_search_results = Restaurant.raw_search('')
      expect(results[0].formatted).not_to be_nil
      expect(results[0].formatted).to eq(raw_search_results['hits'].first['_formatted'])
      expect(results.first.formatted['description'].length).to be < results.first['description'].length
      expect(results.first.formatted['description']).to eq(raw_search_results['hits'].first['_formatted']['description'])
      expect(results.first.formatted['description']).not_to eq(results.first['description'])
    end
  end

  describe 'use_serializer' do
    it 'only uses the attributes from the serializer' do
      o = SerializedDocument.new name: 'test', skip: 'skip me'
      settings = SerializedDocument.meilisearch_settings

      expect(settings.build_document_attributes(o)).to eq({ name: 'test' })
      expect(settings.indexed_field_names(o)).to eq([:name])
    end
  end

  describe 'proximity_precision' do
    it 'can be set to byWord' do
      expect(Color.index.get_settings['proximityPrecision']).to eq('byWord')
    end

    it 'can be set to byAttribute' do
      AsyncHelper.await_meilisearch_tasks(index_uids: [Song::SECURED_INDEX_UID, Song::PUBLIC_INDEX_UID]) do
        Song.create!(name: 'Coconut nut', artist: 'Smokey Mountain', premium: false, released: true)
      end
      expect(Song.index.get_settings['proximityPrecision']).to eq('byAttribute')
    end
  end

  describe 'force_utf8_encoding' do
    it 'converts to utf8' do
      EncodedString.create!
      results = EncodedString.raw_search ''
      expect(results['hits'].first).to include('value' => ' • ')
    end
  end

  describe 'searchable_attributes' do
    # TODO: Add more searchable_attributes tests
    context 'when a searchable attribute is not an attribute' do
      let(:logger) { instance_double('Logger', warn: nil) }

      before do
        allow(Meilisearch::Rails).to receive(:logger).and_return(logger)
      end

      it 'warns the user' do
        People.meilisearch_settings.add_index(safe_index_uid('searchable_attr_spec')) do
          attribute :first_name
          searchable_attributes %i[first_name last_name]
        end

        expect(logger).to have_received(:warn).with(/meilisearch-rails.+last_name/)
      end
    end

    context 'when a searchable attribute is nested' do
      let(:logger) { instance_double('Logger', warn: nil) }

      before do
        allow(Meilisearch::Rails).to receive(:logger).and_return(logger)
      end

      it 'we cannot be certain that it is not defined and don\'t warn the user' do
        Comment.meilisearch_settings.add_index(safe_index_uid('nested_searchable_attr_spec')) do
          attribute :post do
            { title: post&.title }
          end

          searchable_attributes ['post.title']
        end

        expect(logger).not_to have_received(:warn)
      end
    end
  end

  describe 'add_index' do
    let(:private_songs_index) { safe_index_uid('PrivateSongs') }
    let(:public_songs_index) { safe_index_uid('Songs') }

    context 'when an additional index has its own primary key' do
      let(:additional_index_uid) { safe_index_uid('SongsCustomKey') }
      let(:model) do
        stub_const('SongWithCustomIndexKey', Class.new(ActiveRecord::Base))
        SongWithCustomIndexKey.table_name = 'songs'
        SongWithCustomIndexKey.include(Meilisearch::Rails)
        uid = additional_index_uid
        SongWithCustomIndexKey.meilisearch index_uid: safe_index_uid('SongsDefaultKey') do
          add_index uid, primary_key: :name do
            attribute :name
          end
        end
        SongWithCustomIndexKey
      end

      after { Meilisearch::Rails.included_in.delete(model) }

      it 'preserves that key when reindexing after deletion' do
        model.ms_set_settings(true)
        index = model.index(additional_index_uid)
        index.delete.await
        AsyncHelper.await_meilisearch_tasks(index_uids: [additional_index_uid]) { model.reindex! }

        reindexed = Meilisearch::Rails.client.fetch_index(model.index_uid(index_uid: additional_index_uid))
        expect(reindexed.primary_key).to eq('name')
      end
    end

    it 'targets multiple indexes' do
      Song.clear_index!(true)
      songs = AsyncHelper.await_meilisearch_tasks(index_uids: [private_songs_index, public_songs_index]) do
        [
          Song.create!(name: 'Coconut nut', artist: 'Smokey Mountain', premium: false, released: true),
          Song.create!(name: 'Smoking hot', artist: 'Cigarettes before lunch', premium: true, released: true),
          Song.create!(name: 'Floor is lava', artist: 'Volcano', premium: true, released: false)
        ]
      end

      public_song = songs.first

      public_search = Song.search('', index: public_songs_index)
      expect(public_search).to contain_exactly(public_song)

      results = Song.search('', index: private_songs_index)
      expect(results).to match(songs)
    end
  end

  describe 'settings change detection' do
    let(:record) { Color.create name: 'dark-blue', short_name: 'blue' }

    context 'when initializing an index' do
      let(:index) { instance_double(Meilisearch::Rails::SafeIndex, settings: {}, update_settings: nil) }

      around do |example|
        original_indexes = Color.instance_variable_get(:@ms_indexes)
        Color.instance_variable_set(:@ms_indexes, nil)
        example.run
      ensure
        Color.instance_variable_set(:@ms_indexes, original_indexes)
      end

      before do
        allow(Meilisearch::Rails::SafeIndex).to receive(:new).and_return(index)
      end

      it 'fetches and synchronizes settings only once for a cached index' do
        expect(Color.send(:ms_ensure_init)).to eq(index)
        expect(Color.send(:ms_ensure_init)).to eq(index)

        expect(index).to have_received(:settings).once
        expect(index).to have_received(:update_settings).once
      end

      it 'retries initialization if settings synchronization fails' do
        allow(index).to receive(:settings).and_raise(StandardError, 'settings unavailable')

        expect { Color.send(:ms_ensure_init) }.to raise_error(StandardError, 'settings unavailable')

        allow(index).to receive(:settings).and_return({})

        expect(Color.send(:ms_ensure_init)).to eq(index)
        expect(index).to have_received(:settings).twice
      end
    end

    context 'without changing settings' do
      it 'does not call update settings' do
        allow(Color.index).to receive(:update_settings).and_call_original

        record.ms_index!

        expect(Color.index).not_to have_received(:update_settings)
      end
    end

    context 'when server settings change after initialization' do
      it 'does not synchronize settings on document updates' do
        idx = Color.index
        task = idx.update_settings(
          filterable_attributes: ['none']
        )
        idx.wait_for_task task['taskUid']

        allow(idx).to receive(:update_settings).and_call_original

        record.ms_index!

        expect(Color.index).not_to have_received(:update_settings)
      end
    end
  end
end
